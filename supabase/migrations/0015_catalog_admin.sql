-- 0015 Katalog yönetimi (marka, model, alt model): admin ekler, düzenler, pasife alır, toplu yükler
-- Yeni araç girişlerini admin yönetir. Kayıtlar silinmez, pasife alınır (eski ilanlar bozulmasın);
-- yalnızca alt model silinebilir (ilanda alt model metin olarak saklanır). Yetki: ayarlar alanı, düzenleme, iki adımlı doğrulama.

alter table core.brands     add column is_active boolean not null default true;
alter table core.models     add column is_active boolean not null default true;
alter table core.sub_models add column is_active boolean not null default true;

-- Herkese açık listeler yalnızca aktif kayıtları verir
create or replace function api.list_brands(p_vehicle_type text default null) returns jsonb
language sql stable security definer set search_path = core, pg_temp as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', b.id, 'name', b.name) order by b.name), '[]'::jsonb)
    from core.brands b
   where b.is_active
     and (p_vehicle_type is null
          or exists (select 1 from core.brand_vehicle_types t where t.brand_id = b.id and t.vehicle_type = p_vehicle_type))
$$;

create or replace function api.list_models(p_brand integer, p_vehicle_type text default null) returns jsonb
language sql stable security definer set search_path = core, pg_temp as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', id, 'name', name) order by name), '[]'::jsonb)
    from core.models
   where brand_id = p_brand and is_active and (p_vehicle_type is null or vehicle_type = p_vehicle_type)
$$;

create or replace function api.list_sub_models(p_model integer) returns jsonb
language sql stable security definer set search_path = core, pg_temp as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', id, 'name', name) order by name), '[]'::jsonb)
    from core.sub_models where model_id = p_model and is_active
$$;

-- ---------- Yönetici: okuma (pasifler dahil) ----------
create or replace function core._catalog_guard(p_level core.permission_level default 'edit') returns void
language plpgsql stable security definer set search_path = core, pg_temp as $$
begin
  if not core.has_permission('settings', p_level) then
    raise exception 'Katalog yönetimi yetkin yok' using errcode = 'insufficient_privilege';
  end if;
end $$;

create or replace function api.admin_catalog_brands() returns jsonb
language plpgsql stable security definer set search_path = core, pg_temp as $$
begin
  perform core._catalog_guard('view');
  return coalesce((select jsonb_agg(jsonb_build_object(
      'id', b.id, 'name', b.name, 'is_active', b.is_active,
      'vehicle_types', coalesce((select jsonb_agg(t.vehicle_type order by t.vehicle_type) from core.brand_vehicle_types t where t.brand_id = b.id), '[]'::jsonb),
      'model_count', (select count(*) from core.models m where m.brand_id = b.id)) order by b.name)
    from core.brands b), '[]'::jsonb);
end $$;

create or replace function api.admin_catalog_models(p_brand integer) returns jsonb
language plpgsql stable security definer set search_path = core, pg_temp as $$
begin
  perform core._catalog_guard('view');
  return coalesce((select jsonb_agg(jsonb_build_object(
      'id', m.id, 'name', m.name, 'vehicle_type', m.vehicle_type, 'is_active', m.is_active,
      'sub_count', (select count(*) from core.sub_models s where s.model_id = m.id)) order by m.vehicle_type, m.name)
    from core.models m where m.brand_id = p_brand), '[]'::jsonb);
end $$;

create or replace function api.admin_catalog_sub_models(p_model integer) returns jsonb
language plpgsql stable security definer set search_path = core, pg_temp as $$
begin
  perform core._catalog_guard('view');
  return coalesce((select jsonb_agg(jsonb_build_object('id', id, 'name', name, 'is_active', is_active) order by name)
    from core.sub_models where model_id = p_model), '[]'::jsonb);
end $$;

-- ---------- Yönetici: yazma ----------
create or replace function core._catalog_name(p_name text, p_what text) returns text
language plpgsql immutable set search_path = core, pg_temp as $$
declare n text := regexp_replace(trim(coalesce(p_name, '')), '\s+', ' ', 'g');
begin
  if length(n) < 1 or length(n) > 80 then
    raise exception '% adı 1-80 karakter olmalı', p_what using errcode = 'invalid_parameter_value';
  end if;
  return n;
end $$;

create or replace function api.admin_save_brand(p_id integer, p_name text, p_vehicle_types text[], p_active boolean default true) returns integer
language plpgsql security definer set search_path = core, pg_temp as $$
declare v_id int := p_id; n text := core._catalog_name(p_name, 'Marka'); t text; old jsonb;
begin
  perform core._catalog_guard('edit');
  if p_vehicle_types is null or cardinality(p_vehicle_types) = 0 then
    raise exception 'En az bir araç sınıfı seç' using errcode = 'invalid_parameter_value';
  end if;
  foreach t in array p_vehicle_types loop
    if not exists (select 1 from core.vehicle_types where code = t) then
      raise exception 'Geçersiz araç sınıfı: %', t using errcode = 'invalid_parameter_value';
    end if;
  end loop;
  if exists (select 1 from core.brands where lower(name) = lower(n) and id is distinct from v_id) then
    raise exception 'Bu marka zaten var: %', n using errcode = 'invalid_parameter_value';
  end if;
  begin
    if v_id is null then
      insert into core.brands (name, is_active) values (n, coalesce(p_active, true)) returning id into v_id;
    else
      select to_jsonb(b) into old from core.brands b where id = v_id;
      if old is null then raise exception 'Marka bulunamadı' using errcode = 'no_data_found'; end if;
      update core.brands set name = n, is_active = coalesce(p_active, true) where id = v_id;
    end if;
  exception when unique_violation then
    raise exception 'Bu marka zaten var: %', n using errcode = 'invalid_parameter_value';
  end;
  if exists (select 1 from core.brand_vehicle_types bt where bt.brand_id = v_id and bt.vehicle_type <> all (p_vehicle_types)
               and exists (select 1 from core.models m where m.brand_id = v_id and m.vehicle_type = bt.vehicle_type)) then
    raise exception 'Modeli olan bir araç sınıfı markadan çıkarılamaz. Önce modelleri pasife al.' using errcode = 'invalid_parameter_value';
  end if;
  delete from core.brand_vehicle_types where brand_id = v_id and vehicle_type <> all (p_vehicle_types);
  insert into core.brand_vehicle_types (brand_id, vehicle_type)
    select v_id, x from unnest(p_vehicle_types) x on conflict do nothing;
  perform core.write_audit('catalog.brand.save', 'brands', v_id::text, old, jsonb_build_object('name', n, 'is_active', coalesce(p_active, true), 'vehicle_types', to_jsonb(p_vehicle_types)));
  return v_id;
end $$;

create or replace function api.admin_save_model(p_id integer, p_brand integer, p_vehicle_type text, p_name text, p_active boolean default true) returns integer
language plpgsql security definer set search_path = core, pg_temp as $$
declare v_id int := p_id; n text := core._catalog_name(p_name, 'Model'); old jsonb;
begin
  perform core._catalog_guard('edit');
  if exists (select 1 from core.models where brand_id = coalesce(p_brand, (select brand_id from core.models where id = v_id))
               and vehicle_type = coalesce(p_vehicle_type, (select vehicle_type from core.models where id = v_id))
               and lower(name) = lower(n) and id is distinct from v_id) then
    raise exception 'Bu model bu markada zaten var: %', n using errcode = 'invalid_parameter_value';
  end if;
  begin
    if v_id is null then
      if not exists (select 1 from core.brand_vehicle_types where brand_id = p_brand and vehicle_type = p_vehicle_type) then
        raise exception 'Bu marka seçilen araç sınıfında tanımlı değil. Önce markaya sınıfı ekle.' using errcode = 'invalid_parameter_value';
      end if;
      insert into core.models (brand_id, vehicle_type, name, is_active) values (p_brand, p_vehicle_type, n, coalesce(p_active, true)) returning id into v_id;
    else
      select to_jsonb(m) into old from core.models m where id = v_id;
      if old is null then raise exception 'Model bulunamadı' using errcode = 'no_data_found'; end if;
      update core.models set name = n, is_active = coalesce(p_active, true) where id = v_id;   -- marka ve sınıf değişmez
    end if;
  exception when unique_violation then
    raise exception 'Bu model bu markada zaten var: %', n using errcode = 'invalid_parameter_value';
  end;
  perform core.write_audit('catalog.model.save', 'models', v_id::text, old, jsonb_build_object('name', n, 'is_active', coalesce(p_active, true)));
  return v_id;
end $$;

create or replace function api.admin_save_sub_model(p_id integer, p_model integer, p_name text, p_active boolean default true) returns integer
language plpgsql security definer set search_path = core, pg_temp as $$
declare v_id int := p_id; n text := core._catalog_name(p_name, 'Alt model'); old jsonb;
begin
  perform core._catalog_guard('edit');
  if exists (select 1 from core.sub_models where model_id = coalesce(p_model, (select model_id from core.sub_models where id = v_id))
               and lower(name) = lower(n) and id is distinct from v_id) then
    raise exception 'Bu alt model bu modelde zaten var: %', n using errcode = 'invalid_parameter_value';
  end if;
  begin
    if v_id is null then
      if not exists (select 1 from core.models where id = p_model) then
        raise exception 'Model bulunamadı' using errcode = 'no_data_found';
      end if;
      insert into core.sub_models (model_id, name, is_active) values (p_model, n, coalesce(p_active, true)) returning id into v_id;
    else
      select to_jsonb(s) into old from core.sub_models s where id = v_id;
      if old is null then raise exception 'Alt model bulunamadı' using errcode = 'no_data_found'; end if;
      update core.sub_models set name = n, is_active = coalesce(p_active, true) where id = v_id;
    end if;
  exception when unique_violation then
    raise exception 'Bu alt model bu modelde zaten var: %', n using errcode = 'invalid_parameter_value';
  end;
  perform core.write_audit('catalog.sub_model.save', 'sub_models', v_id::text, old, jsonb_build_object('name', n, 'is_active', coalesce(p_active, true)));
  return v_id;
end $$;

create or replace function api.admin_delete_sub_model(p_id integer) returns void
language plpgsql security definer set search_path = core, pg_temp as $$
declare old jsonb;
begin
  perform core._catalog_guard('edit');
  select to_jsonb(s) into old from core.sub_models s where id = p_id;
  if old is null then raise exception 'Alt model bulunamadı' using errcode = 'no_data_found'; end if;
  delete from core.sub_models where id = p_id;
  perform core.write_audit('catalog.sub_model.delete', 'sub_models', p_id::text, old, null);
end $$;

-- Toplu alt model yükleme: [{"brand":"Renault","model":"Clio","name":"1.0 TCe Joy","vehicle_type":"otomobil"}, ...]
-- vehicle_type isteğe bağlı (aynı ada sahip model birden fazla sınıfta varsa gerekir). Var olan kayıt atlanır.
create or replace function api.admin_import_sub_models(p_rows jsonb) returns jsonb
language plpgsql security definer set search_path = core, pg_temp as $$
declare
  r jsonb; i int := 0; v_ins int := 0; v_exist int := 0; v_errs jsonb := '[]'::jsonb;
  v_brand int; v_models int[]; v_name text; v_cnt int;
begin
  perform core._catalog_guard('edit');
  if p_rows is null or jsonb_typeof(p_rows) <> 'array' then
    raise exception 'Satır listesi gönderilmedi' using errcode = 'invalid_parameter_value';
  end if;
  if jsonb_array_length(p_rows) > 5000 then
    raise exception 'Tek seferde en çok 5000 satır yüklenebilir' using errcode = 'invalid_parameter_value';
  end if;
  for r in select * from jsonb_array_elements(p_rows) loop
    i := i + 1;
    begin
      v_name := core._catalog_name(r ->> 'name', 'Alt model');
      select id into v_brand from core.brands where lower(name) = lower(trim(coalesce(r ->> 'brand', '')));
      if v_brand is null then raise exception 'Marka bulunamadı: %', coalesce(r ->> 'brand', ''); end if;
      select array_agg(id) into v_models from core.models
       where brand_id = v_brand and lower(name) = lower(trim(coalesce(r ->> 'model', '')))
         and (nullif(r ->> 'vehicle_type', '') is null or vehicle_type = r ->> 'vehicle_type');
      v_cnt := coalesce(cardinality(v_models), 0);
      if v_cnt = 0 then raise exception 'Model bulunamadı: % %', r ->> 'brand', r ->> 'model'; end if;
      if v_cnt > 1 then raise exception 'Model birden fazla sınıfta var, vehicle_type yaz: % %', r ->> 'brand', r ->> 'model'; end if;
      if exists (select 1 from core.sub_models where model_id = v_models[1] and lower(name) = lower(v_name)) then
        v_exist := v_exist + 1;
      else
        insert into core.sub_models (model_id, name) values (v_models[1], v_name);
        v_ins := v_ins + 1;
      end if;
    exception when others then
      v_errs := v_errs || jsonb_build_object('row', i, 'message', sqlerrm);
    end;
  end loop;
  perform core.write_audit('catalog.sub_model.import', 'sub_models', null, null,
    jsonb_build_object('rows', i, 'inserted', v_ins, 'existing', v_exist, 'errors', jsonb_array_length(v_errs)));
  return jsonb_build_object('rows', i, 'inserted', v_ins, 'existing', v_exist, 'errors', v_errs);
end $$;

-- Erişim: yönetici işlevleri yalnızca giriş yapmış kullanıcıya açık (yetki işlevin içinde denetlenir)
grant execute on function api.admin_catalog_brands(), api.admin_catalog_models(integer), api.admin_catalog_sub_models(integer),
  api.admin_save_brand(integer, text, text[], boolean), api.admin_save_model(integer, integer, text, text, boolean),
  api.admin_save_sub_model(integer, integer, text, boolean), api.admin_delete_sub_model(integer),
  api.admin_import_sub_models(jsonb) to authenticated;
