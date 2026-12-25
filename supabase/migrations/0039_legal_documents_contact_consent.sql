-- 0039 Metinler ve sözleşmeler, kutucukla kabul, ilan iletişim onayı
-- KULLANICI KARARLARI (26 Aralık): sözleşmeleri admin panelinden yazı ya da PDF olarak yükler; ilgili adımda
-- kullanıcı kutucukla kabul eder, okumak isterse tıklayınca sözleşme sayfası açılır; ilan verirken
-- "iletişim bilgilerimin ilanda yayınlanmasını kabul ediyorum" kutucuğu işaretlenmeden devam edilmez.
-- Sözleşme sürümleri silinmez; kim hangi sürümü ne zaman kabul etti kayıtlıdır.
-- Üyelik sözleşmesi (terms) ve KVKK (kvkk) yeni sürümü yayınlanınca mevcut `legal.*_version` ayarı da güncellenir
-- (üye bir sonraki girişte yeniden onay verir). Mevcut tablolara ve veriye dokunmaz; yalnızca yeni nesneler ve 4 tetikleyici.

create schema if not exists legal;

-- ---------- Tablolar ----------
create table legal.documents (
  code       text primary key check (code ~ '^[a-z][a-z0-9_]{1,39}$'),
  title      text not null check (length(btrim(title)) between 3 and 120),
  places     text[] not null default '{}'
             check (places <@ array['signup', 'listing', 'sit_down', 'expertise', 'topup', 'partner_apply']::text[]),
  required   boolean not null default true,
  active     boolean not null default true,
  sort       int not null default 100,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table legal.document_versions (
  id           bigint generated always as identity primary key,
  doc_code     text not null references legal.documents(code),
  version      int not null,
  body         text,
  pdf_path     text,
  note         text,
  published_at timestamptz not null default now(),
  published_by uuid references core.profiles(id),
  unique (doc_code, version),
  check (coalesce(length(btrim(body)), 0) > 0 or pdf_path is not null),
  check (pdf_path is null or pdf_path ~ '^[a-z][a-z0-9_]{1,39}/[A-Za-z0-9._-]{1,120}\.pdf$')
);
create trigger legal_versions_no_change before update or delete on legal.document_versions
  for each row execute function core.prevent_mutation();

create table legal.acceptances (
  id          bigint generated always as identity primary key,
  user_id     uuid not null references core.profiles(id) on delete cascade,
  doc_code    text not null references legal.documents(code),
  version     int not null,
  place       text not null,
  accepted_at timestamptz not null default now()
);
create index acceptances_user_idx on legal.acceptances (user_id, doc_code, version);
create trigger legal_acceptances_no_change before update or delete on legal.acceptances
  for each row execute function core.prevent_mutation();

alter table legal.documents         enable row level security;
alter table legal.document_versions enable row level security;
alter table legal.acceptances       enable row level security;
revoke all on legal.documents, legal.document_versions, legal.acceptances from anon, authenticated;

-- ---------- Başlangıç kayıtları (içerik YOK: admin sonra doldurur; sürümü olmayan sözleşme hiçbir yerde istenmez) ----------
insert into legal.documents (code, title, places, required, sort) values
  ('terms',          'Üyelik sözleşmesi',               array['signup'],        true, 10),
  ('kvkk',           'KVKK aydınlatma metni',           array['signup'],        true, 20),
  ('listing_rules',  'İlan verme kuralları',            array['listing'],       true, 30),
  ('listing_contact','İletişim bilgisi yayın izni',     array[]::text[],        true, 35),
  ('auction_rules',  'Açık artırma katılım şartları',   array['sit_down'],      true, 40),
  ('expertise_terms','Ekspertiz hizmet şartları',       array['expertise'],     true, 50),
  ('topup_terms',    'Cüzdan kullanım şartları',        array['topup'],         true, 60),
  ('partner_terms',  'Vale ve bayi başvuru metni',      array['partner_apply'], true, 70);

-- ---------- Düzenlenebilir kısa metinler (herkese açık ayar) ----------
insert into core.settings (key, value, value_type, area, is_public, description) values
  ('text.listing_contact_consent',   to_jsonb('İletişim bilgilerimin ilan altında yayınlanmasını kabul ediyorum.'::text), 'text', 'general', true, 'İlan verirken iletişim onayı kutucuğu yazısı'),
  ('text.expertise_result_match',    to_jsonb('Ekspertiz sonucuna göre araç sahibi beyanıyla ekspertiz raporu uyumlu. Araç ekspertiz talebi ücreti sizin tarafınıza yansıtılmıştır.'::text), 'text', 'general', true, 'Ekspertiz sonucu uyumlu çıkınca talep edene gösterilen yazı'),
  ('text.expertise_result_differs',  to_jsonb('Ekspertiz sonucu, araç sahibinin beyan ettiği bilgilerden farklı çıktı.'::text), 'text', 'general', true, 'Ekspertiz sonucu farklı çıkınca gösterilen yazı'),
  ('text.expertise_decision_agreed', to_jsonb('Bu farklı bilgilere rağmen araç sahibi ile anlaştım.'::text), 'text', 'general', true, '"Anlaştım" kararı yazısı'),
  ('text.expertise_decision_refused',to_jsonb('Rapor beyandan farklı çıktı, aracı almak istemiyorum; ücret iade edildi.'::text), 'text', 'general', true, '"Almak istemiyorum" kararı yazısı'),
  ('listing.contact_consent_required', to_jsonb(true), 'boolean', 'general', false, 'İlan göndermek için iletişim yayın onayı zorunlu mu')
on conflict (key) do nothing;

-- ---------- İlan: iletişim onayı kaydı ----------
alter table auction.listings add column if not exists contact_consent_at timestamptz;

-- ---------- İç işlevler ----------
create or replace function legal._need(p_level core.permission_level) returns void
language plpgsql stable security definer set search_path = core, pg_temp as $$
begin
  if auth.uid() is null or not core.has_permission('general', p_level) then
    raise exception 'Bu işlem için yetkin yok' using errcode = 'insufficient_privilege';
  end if;
end $$;

-- Geçerli (en son) sürüm
create or replace function legal._current_version(p_code text) returns int
language sql stable security definer set search_path = legal, pg_temp as $$
  select max(version) from legal.document_versions where doc_code = p_code
$$;

-- Kullanıcının bu yerde kabul etmesi gereken ama etmediği sözleşmeler
create or replace function legal._pending(p_user uuid, p_place text)
returns table (code text, title text, version int, has_pdf boolean)
language sql stable security definer set search_path = legal, pg_temp as $$
  select d.code, d.title, v.version, v.pdf_path is not null
    from legal.documents d
    join legal.document_versions v on v.doc_code = d.code and v.version = legal._current_version(d.code)
   where d.active and d.required and p_place = any (d.places)
     and not exists (select 1 from legal.acceptances a
                      where a.user_id = p_user and a.doc_code = d.code and a.version = v.version)
   order by d.sort, d.code
$$;

create or replace function legal.require_accepted(p_user uuid, p_place text) returns void
language plpgsql stable security definer set search_path = legal, pg_temp as $$
declare v_title text;
begin
  select string_agg(title, ', ') into v_title from legal._pending(p_user, p_place);
  if v_title is not null then
    raise exception 'Önce şu metinleri kabul etmelisin: %', v_title using errcode = 'check_violation';
  end if;
end $$;

-- ---------- Tetikleyiciler: kabul sunucuda da zorunlu (yalnızca üyenin kendi işleminde; zamanlanmış işler ve yönetici etkilenmez) ----------
create or replace function legal.trg_seat() returns trigger
language plpgsql security definer set search_path = legal, pg_temp as $$
begin
  if auth.uid() is not null and auth.uid() = new.user_id and new.status = 'seated'
     and (tg_op = 'INSERT' or old.status is distinct from 'seated') then
    perform legal.require_accepted(new.user_id, 'sit_down');
  end if;
  return new;
end $$;
create trigger legal_seat before insert or update of status on auction.seats
  for each row execute function legal.trg_seat();

create or replace function legal.trg_expertise() returns trigger
language plpgsql security definer set search_path = legal, pg_temp as $$
begin
  if auth.uid() is not null and auth.uid() = new.requester_id then
    perform legal.require_accepted(new.requester_id, 'expertise');
  end if;
  return new;
end $$;
create trigger legal_expertise before insert on expertise.requests
  for each row execute function legal.trg_expertise();

create or replace function legal.trg_topup() returns trigger
language plpgsql security definer set search_path = legal, pg_temp as $$
begin
  if auth.uid() is not null and auth.uid() = new.user_id then
    perform legal.require_accepted(new.user_id, 'topup');
  end if;
  return new;
end $$;
create trigger legal_topup before insert on finance.payments
  for each row execute function legal.trg_topup();

create or replace function legal.trg_listing_submit() returns trigger
language plpgsql security definer set search_path = legal, core, pg_temp as $$
begin
  if auth.uid() is not null and auth.uid() = new.owner_id
     and old.status = 'draft' and new.status in ('pending_approval', 'live') then
    perform legal.require_accepted(new.owner_id, 'listing');
    if coalesce((core.get_setting('listing.contact_consent_required') #>> '{}')::boolean, true)
       and new.contact_consent_at is null then
      raise exception 'İletişim bilgilerinin ilanda yayınlanmasını kabul etmelisin' using errcode = 'check_violation';
    end if;
  end if;
  return new;
end $$;
create trigger legal_listing_submit before update of status on auction.listings
  for each row execute function legal.trg_listing_submit();

-- ---------- Üye ve ziyaretçi işlevleri ----------
-- Bir yerde gösterilecek sözleşmeler (yalnızca sürümü olan ve açık olanlar)
create or replace function api.list_legal_documents(p_place text) returns jsonb
language sql stable security definer set search_path = legal, pg_temp as $$
  select coalesce(jsonb_agg(jsonb_build_object(
           'code', d.code, 'title', d.title, 'required', d.required, 'version', v.version, 'has_pdf', v.pdf_path is not null)
         order by d.sort, d.code), '[]'::jsonb)
    from legal.documents d
    join legal.document_versions v on v.doc_code = d.code and v.version = legal._current_version(d.code)
   where d.active and p_place = any (d.places)
$$;

-- Okuma sayfası
create or replace function api.get_legal_document(p_code text) returns jsonb
language plpgsql stable security definer set search_path = legal, pg_temp as $$
declare r record;
begin
  select d.code, d.title, v.version, v.body, v.pdf_path, v.published_at into r
    from legal.documents d
    join legal.document_versions v on v.doc_code = d.code and v.version = legal._current_version(d.code)
   where d.code = p_code and d.active;
  if not found then
    return null;
  end if;
  return jsonb_build_object('code', r.code, 'title', r.title, 'version', r.version, 'body', r.body,
                            'pdf_path', r.pdf_path, 'published_at', r.published_at);
end $$;

-- Üyenin bu yerde henüz kabul etmediği zorunlu sözleşmeler
create or replace function api.my_legal_pending(p_place text) returns jsonb
language plpgsql stable security definer set search_path = legal, pg_temp as $$
begin
  if auth.uid() is null then
    raise exception 'Giriş yapmalısın' using errcode = 'insufficient_privilege';
  end if;
  return coalesce((select jsonb_agg(jsonb_build_object('code', code, 'title', title, 'version', version, 'has_pdf', has_pdf))
                     from legal._pending(auth.uid(), p_place)), '[]'::jsonb);
end $$;

-- Kabul kaydı (geçerli sürüm üzerinden)
create or replace function api.accept_legal(p_place text, p_codes text[]) returns void
language plpgsql security definer set search_path = legal, pg_temp as $$
declare c text; v int;
begin
  if auth.uid() is null then
    raise exception 'Giriş yapmalısın' using errcode = 'insufficient_privilege';
  end if;
  foreach c in array coalesce(p_codes, '{}') loop
    select legal._current_version(d.code) into v from legal.documents d
     where d.code = c and d.active and p_place = any (d.places);
    if v is null then
      raise exception 'Bu metin bu adımda kabul edilemez: %', c using errcode = 'invalid_parameter_value';
    end if;
    if not exists (select 1 from legal.acceptances where user_id = auth.uid() and doc_code = c and version = v) then
      insert into legal.acceptances (user_id, doc_code, version, place) values (auth.uid(), c, v, p_place);
    end if;
  end loop;
end $$;

-- İlan taslağı için iletişim yayın onayı
create or replace function api.accept_listing_contact(p_id uuid) returns void
language plpgsql security definer set search_path = auction, legal, pg_temp as $$
declare l auction.listings; v int;
begin
  select * into l from auction.listings where id = p_id for update;
  if not found or l.owner_id <> auth.uid() then
    raise exception 'İlan bulunamadı' using errcode = 'no_data_found';
  end if;
  if l.status <> 'draft' then
    raise exception 'Bu ilan zaten gönderilmiş' using errcode = 'invalid_parameter_value';
  end if;
  update auction.listings set contact_consent_at = now() where id = p_id and contact_consent_at is null;
  v := legal._current_version('listing_contact');
  if v is not null and not exists (select 1 from legal.acceptances where user_id = auth.uid() and doc_code = 'listing_contact' and version = v) then
    insert into legal.acceptances (user_id, doc_code, version, place) values (auth.uid(), 'listing_contact', v, 'listing');
  end if;
end $$;

-- ---------- Yönetici işlevleri (alan: genel; görmek view, değiştirmek edit; iki adımlı doğrulama şart) ----------
create or replace function api.admin_legal_documents() returns jsonb
language plpgsql stable security definer set search_path = legal, pg_temp as $$
begin
  perform legal._need('view');
  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'code', d.code, 'title', d.title, 'places', d.places, 'required', d.required, 'active', d.active, 'sort', d.sort,
      'version', legal._current_version(d.code),
      'versions', (select count(*) from legal.document_versions x where x.doc_code = d.code),
      'has_body', coalesce((select length(btrim(coalesce(x.body, ''))) > 0 from legal.document_versions x
                             where x.doc_code = d.code and x.version = legal._current_version(d.code)), false),
      'pdf_path', (select x.pdf_path from legal.document_versions x where x.doc_code = d.code and x.version = legal._current_version(d.code)),
      'published_at', (select x.published_at from legal.document_versions x where x.doc_code = d.code and x.version = legal._current_version(d.code)),
      'accepted_current', (select count(distinct a.user_id) from legal.acceptances a
                            where a.doc_code = d.code and a.version = legal._current_version(d.code)),
      'accepted_total', (select count(distinct a.user_id) from legal.acceptances a where a.doc_code = d.code)
    ) order by d.sort, d.code)
    from legal.documents d), '[]'::jsonb);
end $$;

create or replace function api.admin_save_legal_document(
  p_code text, p_title text, p_places text[], p_required boolean, p_active boolean, p_sort int
) returns void
language plpgsql security definer set search_path = legal, core, pg_temp as $$
declare v_old legal.documents;
begin
  perform legal._need('edit');
  select * into v_old from legal.documents where code = p_code;
  if not found then
    insert into legal.documents (code, title, places, required, active, sort)
    values (p_code, btrim(p_title), coalesce(p_places, '{}'), coalesce(p_required, true), coalesce(p_active, true), coalesce(p_sort, 100));
    perform core.write_audit('legal.document_create', 'legal_document', p_code, null,
                             jsonb_build_object('title', p_title, 'places', p_places));
  else
    update legal.documents set title = btrim(p_title), places = coalesce(p_places, '{}'),
           required = coalesce(p_required, true), active = coalesce(p_active, true), sort = coalesce(p_sort, 100),
           updated_at = now()
     where code = p_code;
    perform core.write_audit('legal.document_update', 'legal_document', p_code,
                             jsonb_build_object('title', v_old.title, 'places', v_old.places, 'required', v_old.required, 'active', v_old.active),
                             jsonb_build_object('title', p_title, 'places', p_places, 'required', p_required, 'active', p_active));
  end if;
end $$;

-- Yeni sürüm yayınla (yazı ve/veya PDF). Eski sürümler kalır.
create or replace function api.admin_publish_legal_version(p_code text, p_body text, p_pdf_path text, p_note text default null)
returns int
language plpgsql security definer set search_path = legal, core, pg_temp as $$
declare v int; v_old text;
begin
  perform legal._need('edit');
  if not exists (select 1 from legal.documents where code = p_code) then
    raise exception 'Sözleşme bulunamadı' using errcode = 'no_data_found';
  end if;
  if coalesce(length(btrim(p_body)), 0) = 0 and p_pdf_path is null then
    raise exception 'Metin yazmalı ya da PDF yüklemelisin' using errcode = 'invalid_parameter_value';
  end if;
  if p_pdf_path is not null and p_pdf_path not like p_code || '/%' then
    raise exception 'PDF yolu bu sözleşmenin klasöründe olmalı' using errcode = 'invalid_parameter_value';
  end if;
  perform pg_advisory_xact_lock(hashtext('legal-version:' || p_code));
  v := coalesce(legal._current_version(p_code), 0) + 1;
  insert into legal.document_versions (doc_code, version, body, pdf_path, note, published_by)
  values (p_code, v, nullif(btrim(p_body), ''), p_pdf_path, nullif(btrim(p_note), ''), auth.uid());
  -- Üyelik sözleşmesi ve KVKK: üyelerin yeniden onayı için mevcut sürüm ayarı güncellenir
  if p_code in ('terms', 'kvkk') then
    v_old := core.get_setting_text('legal.' || case when p_code = 'terms' then 'terms' else 'kvkk' end || '_version');
    update core.settings set value = to_jsonb(v::text), updated_at = now(), updated_by = auth.uid()
     where key = 'legal.' || case when p_code = 'terms' then 'terms' else 'kvkk' end || '_version';
    insert into core.settings_history (key, old_value, new_value, changed_by)
    values ('legal.' || case when p_code = 'terms' then 'terms' else 'kvkk' end || '_version', to_jsonb(v_old), to_jsonb(v::text), auth.uid());
  end if;
  perform core.write_audit('legal.version_publish', 'legal_document', p_code, null,
                           jsonb_build_object('version', v, 'has_body', p_body is not null, 'pdf', p_pdf_path is not null));
  return v;
end $$;

create or replace function api.admin_legal_versions(p_code text) returns jsonb
language plpgsql stable security definer set search_path = legal, core, pg_temp as $$
begin
  perform legal._need('view');
  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'version', v.version, 'note', v.note, 'published_at', v.published_at,
      'published_by', (select full_name from core.profiles where id = v.published_by),
      'body', v.body, 'pdf_path', v.pdf_path,
      'accepted', (select count(distinct a.user_id) from legal.acceptances a where a.doc_code = v.doc_code and a.version = v.version)
    ) order by v.version desc)
    from (select * from legal.document_versions where doc_code = p_code order by version desc limit 50) v), '[]'::jsonb);
end $$;

-- Düzenlenebilir kısa metinler
create or replace function api.admin_legal_texts() returns jsonb
language plpgsql stable security definer set search_path = core, legal, pg_temp as $$
begin
  perform legal._need('view');
  return coalesce((select jsonb_agg(jsonb_build_object('key', key, 'value', value #>> '{}', 'description', description) order by key)
                     from core.settings where key like 'text.%'), '[]'::jsonb);
end $$;

create or replace function api.admin_set_legal_text(p_key text, p_value text) returns void
language plpgsql security definer set search_path = core, legal, pg_temp as $$
begin
  perform legal._need('edit');
  if p_key not like 'text.%' then
    raise exception 'Yalnızca metin ayarları değiştirilebilir' using errcode = 'invalid_parameter_value';
  end if;
  if length(btrim(coalesce(p_value, ''))) < 3 or length(p_value) > 600 then
    raise exception 'Metin 3 ile 600 karakter arasında olmalı' using errcode = 'invalid_parameter_value';
  end if;
  perform core.set_setting(p_key, to_jsonb(btrim(p_value)));
end $$;

-- ---------- PDF kovası (herkese açık okunur: sözleşme metni gizli değildir; yalnızca yetkili yönetici yükler) ----------
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('legal-docs', 'legal-docs', true, 5242880, array['application/pdf'])
on conflict (id) do nothing;

create policy legal_docs_insert on storage.objects for insert to authenticated
  with check (bucket_id = 'legal-docs' and core.has_permission('general', 'edit'));

-- ---------- Erişim ----------
revoke all on function
  legal._need(core.permission_level), legal._current_version(text), legal._pending(uuid, text),
  legal.require_accepted(uuid, text), legal.trg_seat(), legal.trg_expertise(), legal.trg_topup(), legal.trg_listing_submit()
  from public, anon, authenticated;

revoke all on function
  api.list_legal_documents(text), api.get_legal_document(text), api.my_legal_pending(text), api.accept_legal(text, text[]),
  api.accept_listing_contact(uuid), api.admin_legal_documents(),
  api.admin_save_legal_document(text, text, text[], boolean, boolean, int),
  api.admin_publish_legal_version(text, text, text, text), api.admin_legal_versions(text),
  api.admin_legal_texts(), api.admin_set_legal_text(text, text)
  from public, anon, authenticated;

grant execute on function api.list_legal_documents(text), api.get_legal_document(text) to anon, authenticated;
grant execute on function api.my_legal_pending(text), api.accept_legal(text, text[]), api.accept_listing_contact(uuid),
  api.admin_legal_documents(), api.admin_save_legal_document(text, text, text[], boolean, boolean, int),
  api.admin_publish_legal_version(text, text, text, text), api.admin_legal_versions(text),
  api.admin_legal_texts(), api.admin_set_legal_text(text, text)
  to authenticated;
