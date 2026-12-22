-- 0028 Donanım şablonları ("Donanımı otomatik işaretle")
-- Admin, bir alt model için (isteğe bağlı model yılı aralığıyla) standart donanım şablonu tanımlar.
-- İlan verici donanım adımında düğmeye basınca şablondaki maddeler işaretlenir; kullanıcı düzeltir.
-- Şablon yoksa düğme çıkmaz. İlanda yine kullanıcının kendi beyanı saklanır (şablon yalnızca ön doldurma).
-- Eşleşme: ilanın modeli (model_id) + alt model adı (harf duyarsız) + model yılı. Aynı alt model için yıl aralıkları çakışamaz.
-- Yetki: katalog yönetimi ile aynı ('settings' alanı; görmek view, değiştirmek edit, aal2).

create table core.feature_templates (
  id           int generated always as identity primary key,
  sub_model_id int not null references core.sub_models(id) on delete cascade,
  year_from    smallint check (year_from between 1950 and 2100),   -- boş: başlangıç sınırı yok
  year_to      smallint check (year_to between 1950 and 2100),     -- boş: bitiş sınırı yok
  created_at   timestamptz not null default now(),
  updated_at   timestamptz not null default now(),
  check (year_from is null or year_to is null or year_from <= year_to)
);
create unique index feature_templates_range_uq
  on core.feature_templates (sub_model_id, coalesce(year_from, 0), coalesce(year_to, 9999));

create table core.feature_template_items (
  template_id int not null references core.feature_templates(id) on delete cascade,
  feature_id  int not null references core.features(id),
  primary key (template_id, feature_id)
);
create index feature_template_items_feature_idx on core.feature_template_items (feature_id);

-- İstemci tablolara doğrudan erişemez; yalnızca aşağıdaki api işlevleri.
alter table core.feature_templates      enable row level security;
alter table core.feature_template_items enable row level security;

-- Aynı alt modelde yıl aralığı çakışması var mı?
create or replace function core._template_overlap(p_sub int, p_from int, p_to int, p_except int) returns boolean
language sql stable set search_path = core, pg_temp as $$
  select exists (
    select 1 from core.feature_templates t
     where t.sub_model_id = p_sub and t.id is distinct from p_except
       and coalesce(t.year_from, 0)    <= coalesce(p_to, 9999)
       and coalesce(t.year_to, 9999)   >= coalesce(p_from, 0))
$$;

-- ---------- Herkese açık: ilan formu için şablon ----------
-- Yalnızca maddelerin numaralarını döndürür (pasif maddeler hariç). Şablon yoksa found=false.
create or replace function api.get_feature_template(p_model integer, p_sub_model text, p_year integer default null) returns jsonb
language plpgsql stable security definer set search_path = core, pg_temp as $$
declare v_t int; v_ids int[];
begin
  if p_model is null or nullif(trim(coalesce(p_sub_model, '')), '') is null then
    return jsonb_build_object('found', false, 'feature_ids', '[]'::jsonb);
  end if;
  select t.id into v_t
    from core.feature_templates t
    join core.sub_models s on s.id = t.sub_model_id and s.is_active
   where s.model_id = p_model
     and lower(s.name) = lower(trim(p_sub_model))
     and ((p_year is not null and (t.year_from is null or t.year_from <= p_year) and (t.year_to is null or t.year_to >= p_year))
          or (p_year is null and t.year_from is null and t.year_to is null))
   order by (t.year_from is not null)::int + (t.year_to is not null)::int desc, t.updated_at desc
   limit 1;
  if v_t is null then
    return jsonb_build_object('found', false, 'feature_ids', '[]'::jsonb);
  end if;
  select coalesce(array_agg(i.feature_id order by i.feature_id), '{}') into v_ids
    from core.feature_template_items i join core.features f on f.id = i.feature_id and f.is_active
   where i.template_id = v_t;
  return jsonb_build_object('found', true, 'feature_ids', to_jsonb(v_ids));
end $$;

-- ---------- Yönetici: okuma ----------
create or replace function api.admin_feature_templates(p_q text default null, p_limit integer default 25, p_offset integer default 0) returns jsonb
language plpgsql stable security definer set search_path = core, pg_temp as $$
declare v_total int; v_items jsonb; q text := nullif(trim(coalesce(p_q, '')), '');
begin
  perform core._catalog_guard('view');
  p_limit := least(greatest(coalesce(p_limit, 25), 1), 5000);
  p_offset := greatest(coalesce(p_offset, 0), 0);
  select count(*) into v_total
    from core.feature_templates t join core.sub_models s on s.id = t.sub_model_id
    join core.models m on m.id = s.model_id join core.brands b on b.id = m.brand_id
   where q is null or b.name ilike '%' || q || '%' or m.name ilike '%' || q || '%' or s.name ilike '%' || q || '%';
  select coalesce(jsonb_agg(z.x order by z.sort_key), '[]'::jsonb) into v_items from (
    select jsonb_build_object(
             'id', t.id, 'brand', b.name, 'model', m.name, 'vehicle_type', m.vehicle_type, 'sub_model', s.name,
             'year_from', t.year_from, 'year_to', t.year_to, 'updated_at', t.updated_at,
             'feature_count', (select count(*) from core.feature_template_items i where i.template_id = t.id),
             'features', coalesce((select jsonb_agg(f.name order by g.sort_order, f.sort_order, f.name)
                                     from core.feature_template_items i join core.features f on f.id = i.feature_id
                                     join core.feature_groups g on g.id = f.group_id where i.template_id = t.id), '[]'::jsonb)) as x,
           lower(b.name) || '|' || lower(m.name) || '|' || lower(s.name) || '|' || lpad(coalesce(t.year_from, 0)::text, 4, '0') as sort_key
      from core.feature_templates t join core.sub_models s on s.id = t.sub_model_id
      join core.models m on m.id = s.model_id join core.brands b on b.id = m.brand_id
     where q is null or b.name ilike '%' || q || '%' or m.name ilike '%' || q || '%' or s.name ilike '%' || q || '%'
     order by sort_key limit p_limit offset p_offset) z;
  return jsonb_build_object('total', v_total, 'items', v_items);
end $$;

create or replace function api.admin_get_feature_template(p_id integer) returns jsonb
language plpgsql stable security definer set search_path = core, pg_temp as $$
declare r jsonb;
begin
  perform core._catalog_guard('view');
  select jsonb_build_object('id', t.id, 'sub_model_id', t.sub_model_id, 'model_id', s.model_id, 'brand_id', m.brand_id,
           'brand', b.name, 'model', m.name, 'sub_model', s.name, 'year_from', t.year_from, 'year_to', t.year_to,
           'feature_ids', coalesce((select jsonb_agg(i.feature_id order by i.feature_id) from core.feature_template_items i where i.template_id = t.id), '[]'::jsonb))
    into r
    from core.feature_templates t join core.sub_models s on s.id = t.sub_model_id
    join core.models m on m.id = s.model_id join core.brands b on b.id = m.brand_id
   where t.id = p_id;
  if r is null then raise exception 'Şablon bulunamadı' using errcode = 'no_data_found'; end if;
  return r;
end $$;

-- ---------- Yönetici: yazma ----------
create or replace function api.admin_save_feature_template(p_id integer, p_sub_model integer, p_from integer, p_to integer, p_features integer[]) returns integer
language plpgsql security definer set search_path = core, pg_temp as $$
declare v_id int := p_id; v_sub int := p_sub_model; old jsonb; f int;
begin
  perform core._catalog_guard('edit');
  if p_features is null or cardinality(p_features) = 0 then
    raise exception 'En az bir donanım seç' using errcode = 'invalid_parameter_value';
  end if;
  if (p_from is not null and p_from not between 1950 and 2100) or (p_to is not null and p_to not between 1950 and 2100) then
    raise exception 'Yıl 1950-2100 arasında olmalı' using errcode = 'invalid_parameter_value';
  end if;
  if p_from is not null and p_to is not null and p_from > p_to then
    raise exception 'Başlangıç yılı bitiş yılından büyük olamaz' using errcode = 'invalid_parameter_value';
  end if;
  if v_id is not null then
    select to_jsonb(t) || jsonb_build_object('feature_ids', coalesce((select jsonb_agg(feature_id) from core.feature_template_items where template_id = t.id), '[]'::jsonb)),
           t.sub_model_id into old, v_sub
      from core.feature_templates t where t.id = v_id;
    if old is null then raise exception 'Şablon bulunamadı' using errcode = 'no_data_found'; end if;
  end if;
  if not exists (select 1 from core.sub_models where id = v_sub) then
    raise exception 'Alt model bulunamadı' using errcode = 'no_data_found';
  end if;
  foreach f in array p_features loop
    if not exists (select 1 from core.features where id = f) then
      raise exception 'Geçersiz donanım numarası: %', f using errcode = 'invalid_parameter_value';
    end if;
  end loop;
  if core._template_overlap(v_sub, p_from, p_to, v_id) then
    raise exception 'Bu alt model için bu yıl aralığıyla çakışan başka bir şablon var' using errcode = 'invalid_parameter_value';
  end if;
  if v_id is null then
    insert into core.feature_templates (sub_model_id, year_from, year_to) values (v_sub, p_from, p_to) returning id into v_id;
  else
    update core.feature_templates set year_from = p_from, year_to = p_to, updated_at = now() where id = v_id;
    delete from core.feature_template_items where template_id = v_id;
  end if;
  insert into core.feature_template_items (template_id, feature_id) select v_id, x from (select distinct unnest(p_features) as x) d;
  perform core.write_audit('catalog.feature_template.save', 'feature_templates', v_id::text, old,
    jsonb_build_object('sub_model_id', v_sub, 'year_from', p_from, 'year_to', p_to, 'feature_count', (select count(distinct x) from unnest(p_features) x)));
  return v_id;
end $$;

create or replace function api.admin_delete_feature_template(p_id integer) returns void
language plpgsql security definer set search_path = core, pg_temp as $$
declare old jsonb;
begin
  perform core._catalog_guard('edit');
  select to_jsonb(t) into old from core.feature_templates t where t.id = p_id;
  if old is null then raise exception 'Şablon bulunamadı' using errcode = 'no_data_found'; end if;
  delete from core.feature_templates where id = p_id;
  perform core.write_audit('catalog.feature_template.delete', 'feature_templates', p_id::text, old, null);
end $$;

-- Toplu yükleme:
-- [{"brand":"Renault","model":"Clio","sub_model":"1.5 dCi Joy","vehicle_type":"otomobil","year_from":2013,"year_to":2019,
--   "features":["ABS","ESP / çekiş kontrolü","Klima"]}, ...]   (features: liste ya da "|" ile ayrılmış metin)
-- Alt model önceden var olmalı (otomatik açılmaz). Aynı alt model + aynı yıl aralığı varsa maddeleri YENİLENİR (güncellenir).
-- Bilinmeyen donanım adı varsa o satır hiç işlenmez. Satır satır hata raporu verir.
create or replace function api.admin_import_feature_templates(p_rows jsonb) returns jsonb
language plpgsql security definer set search_path = core, pg_temp as $$
declare
  r jsonb; i int := 0; v_ins int := 0; v_upd int := 0; v_errs jsonb := '[]'::jsonb;
  v_brand int; v_models int[]; v_sub int; v_cnt int; v_from int; v_to int; v_tpl int;
  v_names text[]; v_name text; v_ids int[]; v_found int[]; v_n int;
begin
  perform core._catalog_guard('edit');
  if p_rows is null or jsonb_typeof(p_rows) <> 'array' then
    raise exception 'Satır listesi gönderilmedi' using errcode = 'invalid_parameter_value';
  end if;
  if jsonb_array_length(p_rows) > 2000 then
    raise exception 'Tek seferde en çok 2000 satır yüklenebilir' using errcode = 'invalid_parameter_value';
  end if;
  for r in select * from jsonb_array_elements(p_rows) loop
    i := i + 1;
    begin
      select id into v_brand from core.brands where lower(name) = lower(trim(coalesce(r ->> 'brand', '')));
      if v_brand is null then raise exception 'Marka bulunamadı: %', coalesce(r ->> 'brand', ''); end if;
      select array_agg(id) into v_models from core.models
       where brand_id = v_brand and lower(name) = lower(trim(coalesce(r ->> 'model', '')))
         and (nullif(r ->> 'vehicle_type', '') is null or vehicle_type = r ->> 'vehicle_type');
      v_cnt := coalesce(cardinality(v_models), 0);
      if v_cnt = 0 then raise exception 'Model bulunamadı: % %', r ->> 'brand', r ->> 'model'; end if;
      if v_cnt > 1 then raise exception 'Model birden fazla sınıfta var, vehicle_type yaz: % %', r ->> 'brand', r ->> 'model'; end if;
      select id into v_sub from core.sub_models
       where model_id = v_models[1] and lower(name) = lower(trim(coalesce(r ->> 'sub_model', '')));
      if v_sub is null then raise exception 'Alt model bulunamadı: % % %', r ->> 'brand', r ->> 'model', coalesce(r ->> 'sub_model', ''); end if;

      begin
        v_from := nullif(trim(coalesce(r ->> 'year_from', '')), '')::int;
        v_to   := nullif(trim(coalesce(r ->> 'year_to', '')), '')::int;
      exception when others then raise exception 'Yıl sayı olmalı';
      end;
      if (v_from is not null and v_from not between 1950 and 2100) or (v_to is not null and v_to not between 1950 and 2100) then
        raise exception 'Yıl 1950-2100 arasında olmalı';
      end if;
      if v_from is not null and v_to is not null and v_from > v_to then raise exception 'Başlangıç yılı bitiş yılından büyük'; end if;

      if jsonb_typeof(r -> 'features') = 'array' then
        select array_agg(trim(x)) into v_names from jsonb_array_elements_text(r -> 'features') x where trim(x) <> '';
      else
        select array_agg(trim(x)) into v_names from unnest(string_to_array(coalesce(r ->> 'features', ''), '|')) x where trim(x) <> '';
      end if;
      if v_names is null or cardinality(v_names) = 0 then raise exception 'Donanım listesi boş'; end if;
      v_ids := '{}';
      foreach v_name in array v_names loop
        select count(*), array_agg(id) into v_n, v_found from core.features where lower(name) = lower(v_name);
        if v_n = 0 then raise exception 'Donanım bulunamadı: %', v_name; end if;
        if v_n > 1 then raise exception 'Bu donanım birden fazla grupta var: %', v_name; end if;
        v_ids := v_ids || v_found[1];
      end loop;

      select id into v_tpl from core.feature_templates
       where sub_model_id = v_sub and coalesce(year_from, 0) = coalesce(v_from, 0) and coalesce(year_to, 9999) = coalesce(v_to, 9999);
      if v_tpl is null then
        if core._template_overlap(v_sub, v_from, v_to, null) then
          raise exception 'Bu alt model için çakışan yıl aralığı var';
        end if;
        insert into core.feature_templates (sub_model_id, year_from, year_to) values (v_sub, v_from, v_to) returning id into v_tpl;
        v_ins := v_ins + 1;
      else
        update core.feature_templates set updated_at = now() where id = v_tpl;
        delete from core.feature_template_items where template_id = v_tpl;
        v_upd := v_upd + 1;
      end if;
      insert into core.feature_template_items (template_id, feature_id) select v_tpl, x from (select distinct unnest(v_ids) as x) d;
    exception when others then
      v_errs := v_errs || jsonb_build_object('row', i, 'message', sqlerrm);
    end;
  end loop;
  perform core.write_audit('catalog.feature_template.import', 'feature_templates', null, null,
    jsonb_build_object('rows', i, 'inserted', v_ins, 'updated', v_upd, 'errors', jsonb_array_length(v_errs)));
  return jsonb_build_object('rows', i, 'inserted', v_ins, 'updated', v_upd, 'errors', v_errs);
end $$;

-- Erişim
revoke execute on function api.admin_feature_templates(text, integer, integer), api.admin_get_feature_template(integer),
  api.admin_save_feature_template(integer, integer, integer, integer, integer[]), api.admin_delete_feature_template(integer),
  api.admin_import_feature_templates(jsonb) from public, anon;
revoke execute on function core._template_overlap(integer, integer, integer, integer) from public, anon, authenticated;
grant execute on function api.get_feature_template(integer, text, integer) to anon, authenticated;
grant execute on function api.admin_feature_templates(text, integer, integer), api.admin_get_feature_template(integer),
  api.admin_save_feature_template(integer, integer, integer, integer, integer[]), api.admin_delete_feature_template(integer),
  api.admin_import_feature_templates(jsonb) to authenticated;
