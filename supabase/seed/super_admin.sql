-- İlk süper yönetici hesabını açar. migration DEĞİL; yalnızca bir kez, kullanıcı onayıyla çalıştırılır.
-- __GECICI_SIFRE__ yerine geçici şifre yazılır (bu dosyaya gerçek şifre YAZILMAZ, depoya gitmez).
-- İlk girişte: şifreyi değiştirmek ve 2 adımlı doğrulama (telefondaki doğrulayıcı uygulama) kurmak zorunludur.
do $$
declare v_role uuid; v_user uuid;
begin
  if exists (select 1 from core.admin_staff where username = 'superadmin') then
    raise exception 'superadmin zaten var';
  end if;
  select id into v_role from core.admin_roles where is_super limit 1;
  if v_role is null then
    insert into core.admin_roles (name, is_super, description) values ('Süper admin', true, 'Tüm alanlarda tam yetki')
      returning id into v_role;
  end if;
  v_user := core._create_login_user(core._staff_email('superadmin'), '__GECICI_SIFRE__', 'Süper Yönetici');
  insert into core.profiles (id, full_name) values (v_user, 'Süper Yönetici') on conflict (id) do update set full_name = 'Süper Yönetici', email = null;
  update core.profiles set email = null where id = v_user;
  insert into core.admin_staff (profile_id, username, title, role_id, must_change_password)
    values (v_user, 'superadmin', 'Kurucu', v_role, true);
  insert into core.audit_log (actor_id, action, entity, entity_id, new_value)
    values (null, 'staff.create', 'admin_staff', v_user::text, jsonb_build_object('username', 'superadmin', 'seed', true));
end $$;
