-- 0012 Üyelik: kayıt bilgileri, onaylar, profil, kurumsal belge kovası
-- Kayıt e-posta + şifre ile yapılır (Supabase Auth). Ad soyad, telefon ve onaylar kayıt isteğiyle
-- (kullanıcı verisi olarak) gelir; sunucu tetikleyicisi bunları profile ve onay defterine yazar.
-- Telefon yalnızca kaydedilir, DOĞRULANMAZ (SMS sağlayıcısı seçilince ilan/masa anında doğrulanır).
-- Hesap türü ve yetki istemciden hiçbir zaman alınmaz.

-- ---------- Sözleşme sürümleri (admin değiştirir; sürüm değişince yeniden onay istenir) ----------
insert into core.settings (key, value, value_type, area, is_public, description) values
  ('legal.terms_version', to_jsonb('1'::text), 'text', 'general', true, 'Üyelik sözleşmesi sürümü'),
  ('legal.kvkk_version',  to_jsonb('1'::text), 'text', 'general', true, 'KVKK aydınlatma metni sürümü')
on conflict (key) do nothing;

-- ---------- Telefon numarası biçimi (+905XXXXXXXXX; geçersizse null) ----------
create or replace function core.normalize_phone(p text) returns text
language sql immutable set search_path = pg_temp as $$
  select case
    when s ~ '^905[0-9]{9}$'     then '+' || s
    when s ~ '^05[0-9]{9}$'      then '+9' || s
    when s ~ '^5[0-9]{9}$'       then '+90' || s
    when s ~ '^00905[0-9]{9}$'   then '+' || substr(s, 3)
    else null end
  from (select regexp_replace(coalesce(p, ''), '[^0-9]', '', 'g') as s) d
$$;

-- ---------- Kayıt tetikleyicisi: profil + onay kaydı ----------
create or replace function core.handle_new_user() returns trigger
language plpgsql security definer set search_path = core, pg_temp as $$
declare
  m        jsonb := coalesce(to_jsonb(new) -> 'raw_user_meta_data', '{}'::jsonb);
  v_name   text  := nullif(left(trim(coalesce(m ->> 'full_name', '')), 100), '');
  v_phone  text  := core.normalize_phone(m ->> 'phone');
  v_terms  text  := core.get_setting_text('legal.terms_version');
  v_kvkk   text  := core.get_setting_text('legal.kvkk_version');
begin
  insert into core.profiles (id, email, full_name, phone) values (new.id, new.email, v_name, v_phone)
  on conflict (id) do nothing;
  if (m ->> 'accepted_terms') = 'true' and (m ->> 'accepted_kvkk') = 'true' then
    insert into core.consents (user_id, type, version) values (new.id, 'terms', v_terms), (new.id, 'kvkk', v_kvkk);
    if (m ->> 'accepted_marketing') = 'true' then
      insert into core.consents (user_id, type, version) values (new.id, 'marketing', '1');
    end if;
  end if;
  return new;
end $$;

-- Ayar metni okuyucu (yoksa boş metin)
create or replace function core.get_setting_text(p_key text) returns text
language sql stable security definer set search_path = core, pg_temp as $$
  select coalesce((select value #>> '{}' from core.settings where key = p_key), '')
$$;

-- ---------- Üye işlevleri ----------
-- Kendi profilim ve onay durumum
create or replace function api.my_profile() returns jsonb
language plpgsql stable security definer set search_path = core, pg_temp as $$
declare p core.profiles; v_terms text; v_kvkk text; v_mkt boolean;
begin
  if auth.uid() is null then
    raise exception 'Giriş yapmalısın' using errcode = 'insufficient_privilege';
  end if;
  select * into p from core.profiles where id = auth.uid();
  if not found then
    raise exception 'Profil bulunamadı' using errcode = 'no_data_found';
  end if;
  v_terms := core.get_setting_text('legal.terms_version');
  v_kvkk  := core.get_setting_text('legal.kvkk_version');
  select accepted into v_mkt from core.consents where user_id = p.id and type = 'marketing'
   order by accepted_at desc, id desc limit 1;
  return jsonb_build_object(
    'id', p.id, 'email', p.email, 'full_name', p.full_name, 'phone', p.phone,
    'phone_verified', p.phone_verified_at is not null,
    'account_type', p.account_type, 'status', p.status,
    'city_id', p.city_id, 'district_id', p.district_id,
    'marketing', coalesce(v_mkt, false),
    'consents_ok',
      exists (select 1 from core.consents c where c.user_id = p.id and c.type = 'terms' and c.accepted and c.version = v_terms)
      and exists (select 1 from core.consents c where c.user_id = p.id and c.type = 'kvkk' and c.accepted and c.version = v_kvkk));
end $$;

-- Sözleşme ve KVKK onayı (güncel sürüm); ticari ileti isteğe bağlı
create or replace function api.accept_consents(p_marketing boolean default false) returns void
language plpgsql security definer set search_path = core, pg_temp as $$
declare v_terms text; v_kvkk text; v_last boolean;
begin
  if auth.uid() is null then
    raise exception 'Giriş yapmalısın' using errcode = 'insufficient_privilege';
  end if;
  v_terms := core.get_setting_text('legal.terms_version');
  v_kvkk  := core.get_setting_text('legal.kvkk_version');
  if not exists (select 1 from core.consents where user_id = auth.uid() and type = 'terms' and accepted and version = v_terms) then
    insert into core.consents (user_id, type, version) values (auth.uid(), 'terms', v_terms);
  end if;
  if not exists (select 1 from core.consents where user_id = auth.uid() and type = 'kvkk' and accepted and version = v_kvkk) then
    insert into core.consents (user_id, type, version) values (auth.uid(), 'kvkk', v_kvkk);
  end if;
  select accepted into v_last from core.consents where user_id = auth.uid() and type = 'marketing'
   order by accepted_at desc, id desc limit 1;
  if coalesce(v_last, false) is distinct from coalesce(p_marketing, false) then
    insert into core.consents (user_id, type, version, accepted) values (auth.uid(), 'marketing', '1', coalesce(p_marketing, false));
  end if;
end $$;

-- Profil güncelleme: telefon değişirse doğrulama sıfırlanır
create or replace function api.update_my_profile(
  p_full_name text, p_phone text, p_city_id smallint default null, p_district_id integer default null
) returns void
language plpgsql security definer set search_path = core, pg_temp as $$
declare v_phone text; p core.profiles;
begin
  if auth.uid() is null then
    raise exception 'Giriş yapmalısın' using errcode = 'insufficient_privilege';
  end if;
  if coalesce(length(trim(p_full_name)), 0) < 3 or length(trim(p_full_name)) > 100 then
    raise exception 'Ad soyad 3-100 karakter olmalı' using errcode = 'invalid_parameter_value';
  end if;
  v_phone := core.normalize_phone(p_phone);
  if v_phone is null then
    raise exception 'Telefon numarası geçersiz (örnek: 05XX XXX XX XX)' using errcode = 'invalid_parameter_value';
  end if;
  if p_district_id is not null and not exists (select 1 from core.districts where id = p_district_id and city_id = p_city_id) then
    raise exception 'Seçilen ilçe bu ile ait değil' using errcode = 'invalid_parameter_value';
  end if;
  select * into p from core.profiles where id = auth.uid() for update;
  update core.profiles set full_name = trim(p_full_name), phone = v_phone,
         phone_verified_at = case when p.phone is not distinct from v_phone then p.phone_verified_at else null end,
         city_id = p_city_id, district_id = p_district_id
   where id = auth.uid();
end $$;

-- ---------- Kurumsal başvuru: belge yolu yalnızca kendi klasörüm olabilir ----------
create or replace function api.apply_corporate(
  p_company text, p_short text, p_tax_office text, p_tax_no text, p_rep_name text, p_rep_tc text,
  p_tax_cert_path text, p_eids_path text
) returns void
language plpgsql security definer set search_path = core, extensions, pg_temp as $$
declare c core.corporate_profiles; v_key text;
begin
  if auth.uid() is null then
    raise exception 'Giriş yapmalısın' using errcode = 'insufficient_privilege';
  end if;
  if not core.module_enabled('corporate') then
    raise exception 'Kurumsal üyelik şu an kapalı' using errcode = 'insufficient_privilege';
  end if;
  if coalesce(length(trim(p_company)), 0) < 3 or coalesce(length(trim(p_short)), 0) < 2 or length(trim(p_short)) > 30
     or coalesce(length(trim(p_tax_office)), 0) < 2 or coalesce(length(trim(p_rep_name)), 0) < 3 then
    raise exception 'Firma bilgileri eksik ya da geçersiz' using errcode = 'invalid_parameter_value';
  end if;
  if p_tax_no !~ '^[0-9]{10}$' then
    raise exception 'Vergi numarası 10 haneli olmalı' using errcode = 'invalid_parameter_value';
  end if;
  if not core.valid_tc(p_rep_tc) then
    raise exception 'T.C. kimlik numarası geçersiz' using errcode = 'invalid_parameter_value';
  end if;
  if coalesce(length(p_tax_cert_path), 0) < 3 or coalesce(length(p_eids_path), 0) < 3 then
    raise exception 'Vergi levhası ve EİDS yetki belgesi zorunlu' using errcode = 'invalid_parameter_value';
  end if;
  -- belgeler kendi klasörümde olmalı (başkasının dosyasını gösteremem)
  if left(p_tax_cert_path, 37) <> auth.uid()::text || '/' or left(p_eids_path, 37) <> auth.uid()::text || '/'
     or position('..' in p_tax_cert_path) > 0 or position('..' in p_eids_path) > 0 then
    raise exception 'Belge yolu geçersiz' using errcode = 'invalid_parameter_value';
  end if;
  select * into c from core.corporate_profiles where user_id = auth.uid() for update;
  if found and c.status <> 'rejected' then
    raise exception 'Zaten bir kurumsal başvurun var' using errcode = 'invalid_parameter_value';
  end if;
  v_key := core._pii_key();
  if found then
    update core.corporate_profiles set company_name = trim(p_company), short_name = trim(p_short), tax_office = trim(p_tax_office),
      tax_no = p_tax_no, rep_name = trim(p_rep_name), rep_tc_enc = pgp_sym_encrypt(p_rep_tc, v_key),
      rep_tc_hash = encode(hmac(p_rep_tc, v_key, 'sha256'), 'hex'), tax_cert_path = p_tax_cert_path, eids_auth_path = p_eids_path,
      status = 'pending', decision_note = null, decided_by = null, decided_at = null
     where user_id = auth.uid();
  else
    insert into core.corporate_profiles (user_id, company_name, short_name, tax_office, tax_no, rep_name, rep_tc_enc, rep_tc_hash,
                                         tax_cert_path, eids_auth_path)
    values (auth.uid(), trim(p_company), trim(p_short), trim(p_tax_office), p_tax_no, trim(p_rep_name),
            pgp_sym_encrypt(p_rep_tc, v_key), encode(hmac(p_rep_tc, v_key, 'sha256'), 'hex'), p_tax_cert_path, p_eids_path);
  end if;
end $$;

-- ---------- Kurumsal belge kovası (özel; en çok 10 MB; PDF, JPEG, PNG) ----------
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('corporate-docs', 'corporate-docs', false, 10485760, array['application/pdf', 'image/jpeg', 'image/png'])
on conflict (id) do nothing;

-- Üye yalnızca kendi klasörüne (<kullanıcı id>/...) yükler ve yalnızca onu görür; yetkili yönetici hepsini görür.
-- Güncelleme ve silme politikası yok: yüklenen belge değiştirilemez (yenisi başka adla yüklenir).
create policy corporate_docs_insert on storage.objects for insert to authenticated
  with check (bucket_id = 'corporate-docs' and (storage.foldername(name))[1] = auth.uid()::text);
create policy corporate_docs_select on storage.objects for select to authenticated
  using (bucket_id = 'corporate-docs'
         and ((storage.foldername(name))[1] = auth.uid()::text or core.has_permission('users', 'view')));

-- ---------- Erişim ----------
grant execute on function api.my_profile(), api.accept_consents(boolean),
                          api.update_my_profile(text, text, smallint, integer) to authenticated;
