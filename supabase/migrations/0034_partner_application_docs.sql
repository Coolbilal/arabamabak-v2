-- 0034 Vale ve bayi başvuru belgeleri: özel Storage kovası
-- Başvuru formu üyelik gerektirmez (anonim). Belgeler özel kovaya, tahmin edilemez klasöre yüklenir:
--   <rastgele uuid>/<dosya>   (formda tarayıcı uuid üretir; tüm belgeler aynı klasörde)
-- Kova yalnızca ilgili başvuru modülü AÇIKKEN yüklemeye izin verir. Okuma yalnızca yetkili yönetici (expertise ya da dealer, görmek).
-- Güncelleme ve silme politikası YOK (reddedilenler expertise.file_deletions kuyruğuyla sunucuda silinir).
-- Başvuru kaydı belge yollarının bu biçimde olmasını tetikleyiciyle ister (başkasının dosyasını göstermek mümkün olmasın).

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('partner-applications', 'partner-applications', false, 10485760, array['application/pdf', 'image/jpeg', 'image/png'])
on conflict (id) do nothing;

-- Dosya adı: <uuid>/<güvenli ad>
create or replace function expertise._application_path_ok(p_path text) returns boolean
language sql immutable set search_path = pg_temp as $$
  select coalesce(p_path ~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}/[A-Za-z0-9._-]{1,120}$', false)
         and position('..' in p_path) = 0
$$;

create or replace function expertise._can_upload_application(p_name text) returns boolean
language sql stable security definer set search_path = core, expertise, pg_temp as $$
  select expertise._application_path_ok(p_name)
     and (core.module_enabled('valet_application') or core.module_enabled('dealer_application'))
$$;

create or replace function expertise._can_read_application(p_name text) returns boolean
language sql stable security definer set search_path = core, expertise, pg_temp as $$
  select core.has_permission('expertise', 'view') or core.has_permission('dealer', 'view')
$$;

revoke all on function expertise._can_upload_application(text), expertise._can_read_application(text) from public;
grant execute on function expertise._can_upload_application(text) to anon, authenticated;
grant execute on function expertise._can_read_application(text) to authenticated;

create policy partner_apps_insert on storage.objects for insert to anon, authenticated
  with check (bucket_id = 'partner-applications' and expertise._can_upload_application(name));
create policy partner_apps_select on storage.objects for select to authenticated
  using (bucket_id = 'partner-applications' and expertise._can_read_application(name));

-- Başvuru kaydındaki belge yolları aynı klasörde ve geçerli biçimde olmalı
create or replace function expertise.check_application_paths() returns trigger
language plpgsql set search_path = expertise, pg_temp as $$
declare v_paths text[]; p text; v_folder text;
begin
  if tg_table_name = 'valet_applications' then
    v_paths := array[new.photo_path, new.record_path, new.residence_path, new.cv_path];
  else
    v_paths := new.doc_paths;
  end if;
  foreach p in array coalesce(v_paths, '{}') loop
    if p is null then continue; end if;
    if not expertise._application_path_ok(p) then
      raise exception 'Belge yolu geçersiz' using errcode = 'invalid_parameter_value';
    end if;
    if v_folder is null then v_folder := split_part(p, '/', 1);
    elsif split_part(p, '/', 1) <> v_folder then
      raise exception 'Belgeler aynı başvuru klasöründe olmalı' using errcode = 'invalid_parameter_value';
    end if;
  end loop;
  return new;
end $$;
revoke all on function expertise.check_application_paths() from public, anon, authenticated;

create trigger valet_applications_paths before insert on expertise.valet_applications
  for each row execute function expertise.check_application_paths();
create trigger dealer_applications_paths before insert on expertise.dealer_applications
  for each row execute function expertise.check_application_paths();
-- Modül anahtarları (valet_application, dealer_application) 0001'den beri var ve kapalı başlar; admin açar.

-- Yönetici başvuru belgelerinin yollarını alır (belgeyi imzalı bağlantıyla açar). Her görüntüleme denetim kaydına yazılır.
-- p_kind: 'valet' (alan expertise) ya da 'dealer' (alan dealer); görmek yeterli.
create or replace function api.admin_application_files(p_kind text, p_id uuid) returns jsonb
language plpgsql security definer set search_path = expertise, core, pg_temp as $$
declare v expertise.valet_applications; d expertise.dealer_applications; v_res jsonb; i int := 0; p text;
begin
  if p_kind = 'valet' then
    if not core.has_permission('expertise', 'view') then
      raise exception 'Yetkin yok' using errcode = 'insufficient_privilege';
    end if;
    select * into v from expertise.valet_applications where id = p_id;
    if not found then raise exception 'Başvuru bulunamadı' using errcode = 'no_data_found'; end if;
    v_res := jsonb_build_array(
      jsonb_build_object('label', 'Fotoğraf', 'path', v.photo_path),
      jsonb_build_object('label', 'Sicil kaydı', 'path', v.record_path),
      jsonb_build_object('label', 'İkametgah', 'path', v.residence_path),
      jsonb_build_object('label', 'CV', 'path', v.cv_path));
  elsif p_kind = 'dealer' then
    if not core.has_permission('dealer', 'view') then
      raise exception 'Yetkin yok' using errcode = 'insufficient_privilege';
    end if;
    select * into d from expertise.dealer_applications where id = p_id;
    if not found then raise exception 'Başvuru bulunamadı' using errcode = 'no_data_found'; end if;
    v_res := '[]'::jsonb;
    foreach p in array coalesce(d.doc_paths, '{}') loop
      i := i + 1;
      v_res := v_res || jsonb_build_array(jsonb_build_object('label', 'Belge ' || i, 'path', p));
    end loop;
  else
    raise exception 'Geçersiz tür' using errcode = 'invalid_parameter_value';
  end if;
  perform core.write_audit('expertise.application_files_view', p_kind || '_applications', p_id::text, null, jsonb_build_object('kind', p_kind));
  return v_res;
end $$;
revoke all on function api.admin_application_files(text, uuid) from public, anon;
grant execute on function api.admin_application_files(text, uuid) to authenticated;
