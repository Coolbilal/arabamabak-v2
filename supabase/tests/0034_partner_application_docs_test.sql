-- 0034 Başvuru belgeleri kovası: davranış denemeleri. Hata olursa betik durur.
\set ON_ERROR_STOP on
begin;

-- 1) Yol biçimi
do $$ begin
  assert expertise._application_path_ok('3f2b8c1e-0a4d-4c8e-9b1a-5d6e7f8a9b0c/foto.jpg');
  assert not expertise._application_path_ok('foto.jpg');
  assert not expertise._application_path_ok('3f2b8c1e-0a4d-4c8e-9b1a-5d6e7f8a9b0c/../x.jpg');
  assert not expertise._application_path_ok('3f2b8c1e-0a4d-4c8e-9b1a-5d6e7f8a9b0c/a/b.jpg');
  assert not expertise._application_path_ok('3F2B8C1E-0A4D-4C8E-9B1A-5D6E7F8A9B0C/foto.jpg'), 'büyük harf uuid yok';
  assert not expertise._application_path_ok(null);
end $$;

-- 2) Kova özel ve doğru ayarlı
do $$ declare b record; begin
  select * into b from storage.buckets where id = 'partner-applications';
  assert found and b.public = false and b.file_size_limit = 10485760;
  assert b.allowed_mime_types @> array['application/pdf','image/jpeg','image/png'];
  assert (select count(*) from pg_policies where schemaname = 'storage' and tablename = 'objects' and policyname like 'partner_apps_%') = 2;
  assert not exists (select 1 from pg_policies where schemaname = 'storage' and tablename = 'objects'
                      and policyname like 'partner_apps_%' and cmd in ('UPDATE', 'DELETE')), 'güncelleme/silme politikası yok';
end $$;

-- 3) Modül kapalıyken yükleme izni yok, açıkken var
do $$ begin
  update core.module_flags set enabled = false where module in ('valet_application', 'dealer_application');
  assert not expertise._can_upload_application('3f2b8c1e-0a4d-4c8e-9b1a-5d6e7f8a9b0c/foto.jpg');
  update core.module_flags set enabled = true where module = 'valet_application';
  assert expertise._can_upload_application('3f2b8c1e-0a4d-4c8e-9b1a-5d6e7f8a9b0c/foto.jpg');
  assert not expertise._can_upload_application('kötü/yol.jpg');
  update core.module_flags set enabled = false where module = 'valet_application';
  update core.module_flags set enabled = true where module = 'dealer_application';
  assert expertise._can_upload_application('3f2b8c1e-0a4d-4c8e-9b1a-5d6e7f8a9b0c/vergi.pdf');
end $$;

-- 4) Başvuru kaydı: geçersiz ve karışık klasör reddedilir, doğru yol kabul edilir
update core.module_flags set enabled = true where module in ('valet_application', 'dealer_application');
do $$ declare v_city smallint; v_id uuid; begin
  select id into v_city from core.cities order by id limit 1;
  begin
    perform api.submit_valet_application('Ali Veli Yılmaz', '05321112233', null, v_city, null, 'B', 'On yıl deneyim', null,
      'foto.jpg', '3f2b8c1e-0a4d-4c8e-9b1a-5d6e7f8a9b0c/s.pdf', '3f2b8c1e-0a4d-4c8e-9b1a-5d6e7f8a9b0c/i.pdf', '3f2b8c1e-0a4d-4c8e-9b1a-5d6e7f8a9b0c/cv.pdf', 'Test Mah. Test Sok. No:1');
    assert false, 'düz dosya adı reddedilmeli';
  exception when invalid_parameter_value then null; end;
  begin
    perform api.submit_valet_application('Ali Veli Yılmaz', '05321112233', null, v_city, null, 'B', 'On yıl deneyim', null,
      '3f2b8c1e-0a4d-4c8e-9b1a-5d6e7f8a9b0c/f.jpg', '4f2b8c1e-0a4d-4c8e-9b1a-5d6e7f8a9b0c/s.pdf', '3f2b8c1e-0a4d-4c8e-9b1a-5d6e7f8a9b0c/i.pdf', '3f2b8c1e-0a4d-4c8e-9b1a-5d6e7f8a9b0c/cv.pdf', 'Test Mah. Test Sok. No:1');
    assert false, 'farklı klasörler reddedilmeli';
  exception when invalid_parameter_value then null; end;
  v_id := api.submit_valet_application('Ali Veli Yılmaz', '05321112233', null, v_city, null, 'B', 'On yıl deneyim', null,
      '3f2b8c1e-0a4d-4c8e-9b1a-5d6e7f8a9b0c/f.jpg', '3f2b8c1e-0a4d-4c8e-9b1a-5d6e7f8a9b0c/s.pdf',
      '3f2b8c1e-0a4d-4c8e-9b1a-5d6e7f8a9b0c/i.pdf', '3f2b8c1e-0a4d-4c8e-9b1a-5d6e7f8a9b0c/cv.pdf', 'Test Mah. Test Sok. No:1');
  assert v_id is not null;
  v_id := api.submit_dealer_application('Test Oto Ltd', 'Kadıköy', '1234567890', 'Ayşe Kaya', '02161234567', null, v_city, null,
      'Örnek mah. örnek cad. no 1', 'Beş yıllık bayi', array['5f2b8c1e-0a4d-4c8e-9b1a-5d6e7f8a9b0c/vergi.pdf', '5f2b8c1e-0a4d-4c8e-9b1a-5d6e7f8a9b0c/yetki.pdf']);
  assert v_id is not null;
  begin
    perform api.submit_dealer_application('Test Oto 2', 'Kadıköy', '1234567891', 'Ayşe Kaya', '02161234568', null, v_city, null,
      'Örnek mah. örnek cad. no 1', 'Beş yıllık bayi', array['../vergi.pdf']);
    assert false, 'geçersiz bayi belge yolu reddedilmeli';
  exception when invalid_parameter_value then null; end;
end $$;

-- 5) Yetkiler: yükleme işlevi anon'a açık, okuma işlevi yalnızca üyeye
do $$ begin
  assert has_function_privilege('anon', 'expertise._can_upload_application(text)', 'execute');
  assert not has_function_privilege('anon', 'expertise._can_read_application(text)', 'execute');
  assert not has_function_privilege('anon', 'expertise.check_application_paths()', 'execute');
end $$;

-- 6) Yönetici belge yolları: yetkisiz reddedilir, yetkili görür; anon'a kapalı
do $$ begin
  assert not has_function_privilege('anon', 'api.admin_application_files(text, uuid)', 'execute');
  assert has_function_privilege('authenticated', 'api.admin_application_files(text, uuid)', 'execute');
end $$;
insert into auth.users (id, email) values ('00000000-0000-0000-0000-0000000000c1', 'super34@test'), ('00000000-0000-0000-0000-0000000000c2', 'plain34@test');
insert into core.admin_roles (id, name, is_super) values ('10000000-0000-0000-0000-0000000000c1', 'Süper 34', true);
insert into core.admin_staff (profile_id, username, role_id) values ('00000000-0000-0000-0000-0000000000c1', 'super34', '10000000-0000-0000-0000-0000000000c1');
create or replace function pg_temp.as_user(p_id uuid, p_aal text default 'aal2') returns void language plpgsql as $f$
begin
  perform set_config('request.jwt.claims', json_build_object('sub', p_id, 'aal', p_aal)::text, true);
  set local role authenticated;
end $f$;
grant execute on function pg_temp.as_user(uuid, text) to public;
do $$ declare v_app uuid; v_dapp uuid; r jsonb; begin
  select id into v_app from expertise.valet_applications limit 1;
  select id into v_dapp from expertise.dealer_applications limit 1;
  perform pg_temp.as_user('00000000-0000-0000-0000-0000000000c2');
  begin perform api.admin_application_files('valet', v_app); assert false, 'yetkisiz görmemeli';
  exception when insufficient_privilege then null; end;
  reset role;
  perform pg_temp.as_user('00000000-0000-0000-0000-0000000000c1');
  r := api.admin_application_files('valet', v_app);
  assert jsonb_array_length(r) = 4 and r -> 0 ->> 'label' = 'Fotoğraf';
  r := api.admin_application_files('dealer', v_dapp);
  assert jsonb_array_length(r) = 2;
  begin perform api.admin_application_files('xyz', v_app); assert false;
  exception when invalid_parameter_value then null; end;
  reset role;
  assert exists (select 1 from core.audit_log where action = 'expertise.application_files_view');
end $$;

rollback;
select '0034 testleri tamam' as sonuc;
