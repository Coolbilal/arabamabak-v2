-- 0030 ekspertiz yönetimi denemeleri: başvuru, hesap açma, vale/bayi listeleri, talep panosu, bayi değiştirme, geçmiş.
-- Hata olursa betik durur.
\set ON_ERROR_STOP on
begin;

insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000000f1','uye@test'),
  ('00000000-0000-0000-0000-0000000000f3','super@test'),
  ('00000000-0000-0000-0000-0000000000f4','izleyici@test');
insert into core.admin_roles (id, name, is_super) values
  ('10000000-0000-0000-0000-0000000000f1','Süper admin', true),
  ('10000000-0000-0000-0000-0000000000f2','Ekspertiz izleyici', false);
insert into core.admin_role_permissions values ('10000000-0000-0000-0000-0000000000f2','expertise','view');
insert into core.admin_staff (profile_id, username, role_id) values
  ('00000000-0000-0000-0000-0000000000f3','superf','10000000-0000-0000-0000-0000000000f1'),
  ('00000000-0000-0000-0000-0000000000f4','izleyicif','10000000-0000-0000-0000-0000000000f2');

create or replace function pg_temp.as_user(p_id uuid, p_aal text default 'aal2') returns void language plpgsql as $f$
begin
  perform set_config('request.jwt.claims', json_build_object('sub', p_id, 'aal', p_aal)::text, true);
  set local role authenticated;
end $f$;

create temp table ids (name text primary key, id uuid);
grant all on ids to anon, authenticated;

update core.module_flags set enabled = true where module in ('expertise', 'valet_application', 'dealer_application');
update core.city_service_flags set enabled = true where service = 'expertise' and city_id in (34, 6);

-- 1) Anonim başvurular
set local role anon;
select set_config('request.jwt.claims', '', true);
do $$ declare a uuid; begin
  a := api.submit_valet_application('Ali Vale Test', '05321112233', null, 34::smallint, null, 'B', 'Beş yıl deneyim', null, 'a/foto.jpg', 'a/sicil.pdf', 'a/ikamet.pdf', 'a/cv.pdf', 'Test Mah. Test Sok. No:1');
  insert into ids values ('va1', a);
  a := api.submit_valet_application('Veli Ankara Vale', '05329998877', null, 6::smallint, null, 'B', 'Üç yıl deneyim', null, 'b/foto.jpg', 'b/sicil.pdf', 'b/ikamet.pdf', 'b/cv.pdf', 'Test Mah. Test Sok. No:1');
  insert into ids values ('va2', a);
  a := api.submit_dealer_application('Test Oto Ekspertiz', 'Kadıköy', '1234567890', 'Kemal Bayi', '02161112233', null, 34::smallint, null,
                                      'Bağdat Cad. No:10 Kadıköy', 'On yıl ekspertiz deneyimi', array['d/vergi.pdf']);
  insert into ids values ('da1', a);
end $$;
reset role;

-- 2) Yetki: üye ve aal1 yönetici ve ekspertiz izleyici (yalnızca görür)
select pg_temp.as_user('00000000-0000-0000-0000-0000000000f1');
do $$ begin
  begin perform api.admin_list_valet_applications(); raise exception 'üye listeledi'; exception when insufficient_privilege then null; end;
  begin perform api.admin_expertise_board(); raise exception 'üye panoyu gördü'; exception when insufficient_privilege then null; end;
  begin perform api.admin_activate_valet((select id from ids where name='va1'), 'x.vale', 'GeciciSifre12345'); raise exception 'üye hesap açtı';
  exception when insufficient_privilege then null; end;
end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000f3', 'aal1');
do $$ begin
  begin perform api.admin_list_valets(); raise exception 'aal1 yönetici listeledi'; exception when insufficient_privilege then null; end;
end $$;
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000f4');
do $$ begin
  assert (api.admin_list_valet_applications() ->> 'total')::int = 2, 'izleyici başvuruları görür';
  begin perform api.admin_activate_valet((select id from ids where name='va1'), 'x.vale', 'GeciciSifre12345'); raise exception 'izleyici hesap açtı';
  exception when insufficient_privilege then null; end;
  begin perform api.admin_list_dealer_applications(); raise exception 'izleyici bayi alanını gördü'; exception when insufficient_privilege then null; end;
end $$;
reset role;

-- 3) Vale: onayla ve hesabı aç
select pg_temp.as_user('00000000-0000-0000-0000-0000000000f3');
do $$ declare j jsonb; v uuid; begin
  j := api.admin_list_valet_applications('pending');
  assert (j -> 'counts' ->> 'pending')::int = 2 and (j ->> 'total')::int = 2, 'iki bekleyen';
  assert j -> 'items' -> 0 ->> 'city' is not null, 'il adı gelir';
  assert (api.admin_list_valet_applications(null, 6::smallint) ->> 'total')::int = 1, 'il süzgeci';
  assert (api.admin_list_valet_applications(null, null, 'Veli') ->> 'total')::int = 1, 'ad araması';
  begin perform api.admin_activate_valet((select id from ids where name='va1'), 'AB', 'GeciciSifre12345'); raise exception 'kısa kullanıcı adı';
  exception when invalid_parameter_value then null; end;
  begin perform api.admin_activate_valet((select id from ids where name='va1'), 'ali.vale', 'kisa'); raise exception 'kısa şifre';
  exception when invalid_parameter_value then null; end;
  v := api.admin_activate_valet((select id from ids where name='va1'), 'Ali.Vale', 'GeciciSifre12345', 'Belgeler tamam');
  insert into ids values ('v1', v);
  begin perform api.admin_activate_valet((select id from ids where name='va1'), 'ali.vale2', 'GeciciSifre12345'); raise exception 'ikinci aktivasyon';
  exception when no_data_found then null; end;
  begin perform api.admin_activate_valet((select id from ids where name='va2'), 'ali.vale', 'GeciciSifre12345'); raise exception 'aynı kullanıcı adı';
  exception when invalid_parameter_value then null; end;
  v := api.admin_activate_valet((select id from ids where name='va2'), 'veli.ankara', 'GeciciSifre12345');
  insert into ids values ('v2', v);
end $$;
reset role;
do $$ begin
  assert (select status from expertise.valet_applications where id = (select id from ids where name='va1')) = 'activated';
  assert (select count(*) from expertise.valets where user_id = (select id from ids where name='v1') and city_id = 34 and status = 'active') = 1;
  assert (select username from expertise.partner_logins where user_id = (select id from ids where name='v1')) = 'ali.vale', 'küçük harfe çevrilir';
  assert (select must_change_password from expertise.partner_logins where user_id = (select id from ids where name='v1'));
  assert (select email from auth.users where id = (select id from ids where name='v1')) = 'ali.vale@panel.arabamabak.invalid';
  assert (select email from core.profiles where id = (select id from ids where name='v1')) is null, 'sentetik e-posta profilde yok';
  assert (select count(*) from core.admin_staff where profile_id = (select id from ids where name='v1')) = 0, 'vale yönetici değil';
  assert (select count(*) from core.audit_log where action = 'expertise.valet_activate') = 2, 'denetim kaydı';
end $$;

-- 4) Vale listesi, şifre sıfırlama, ilk giriş şifre değişimi
select pg_temp.as_user('00000000-0000-0000-0000-0000000000f3');
do $$ declare j jsonb; begin
  j := api.admin_list_valets();
  assert (j ->> 'total')::int = 2 and (j -> 'counts' ->> 'active')::int = 2;
  assert (api.admin_list_valets(null, null, 6::smallint) ->> 'total')::int = 1, 'il süzgeci';
  assert (api.admin_list_valets('ali.vale') ->> 'total')::int = 1, 'kullanıcı adıyla arama';
  assert (j -> 'items' -> 0 ->> 'username') is not null and (j -> 'items' -> 0 ->> 'open_jobs')::int = 0;
  perform api.admin_set_valet_status((select id from ids where name='v2'), 'suspended');
  assert (api.admin_list_valets(null, 'suspended') ->> 'total')::int = 1, 'askıdakiler';
  perform api.admin_set_valet_status((select id from ids where name='v2'), 'active');
  begin perform api.admin_reset_partner_password((select id from ids where name='v1'), 'kisa'); raise exception 'kısa şifre';
  exception when invalid_parameter_value then null; end;
end $$;
reset role;
select pg_temp.as_user((select id from ids where name='v1'));
do $$ begin
  perform api.partner_password_changed();
  begin perform api.admin_list_valets(); raise exception 'vale yönetici işlevi çağırdı'; exception when insufficient_privilege then null; end;
end $$;
reset role;
do $$ begin assert not (select must_change_password from expertise.partner_logins where user_id = (select id from ids where name='v1')); end $$;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000f3');
select api.admin_reset_partner_password((select id from ids where name='v1'), 'YeniGecici123456');
reset role;
do $$ begin
  assert (select must_change_password from expertise.partner_logins where user_id = (select id from ids where name='v1')), 'şifre sıfırlanınca yeniden değişim şart';
  assert (select last_reset_at from expertise.partner_logins where user_id = (select id from ids where name='v1')) is not null;
end $$;

-- 5) Bayi: başvuru, hesap açma, liste, aç/kapat
select pg_temp.as_user('00000000-0000-0000-0000-0000000000f3');
do $$ declare j jsonb; d uuid; begin
  j := api.admin_list_dealer_applications('pending');
  assert (j ->> 'total')::int = 1 and j -> 'items' -> 0 ->> 'tax_no' = '1234567890' and (j -> 'items' -> 0 ->> 'doc_count')::int = 1;
  assert (api.admin_list_dealer_applications(null, null, '12345') ->> 'total')::int = 1, 'vergi no ile arama';
  d := api.admin_activate_dealer((select id from ids where name='da1'), 'bayi.kadikoy', 'GeciciSifre12345');
  insert into ids values ('d1', d);
  assert (select status from expertise.dealer_applications where id = (select id from ids where name='da1')) = 'activated';
  j := api.admin_list_dealers();
  assert (j ->> 'total')::int = 1 and j -> 'items' -> 0 ->> 'kind' = 'franchise' and j -> 'items' -> 0 ->> 'username' = 'bayi.kadikoy';
  assert (api.admin_list_dealers(null, 'contracted') ->> 'total')::int = 0;
  begin perform api.admin_activate_dealer((select id from ids where name='da1'), 'baska.ad', 'GeciciSifre12345'); raise exception 'ikinci aktivasyon';
  exception when no_data_found then null; end;
  -- anlaşmalı firmalar elle eklenir
  insert into ids values ('dc1', api.admin_save_dealer(null, 'contracted', 'Ankara Anlaşmalı Ekspertiz', 6::smallint, null, 'Çankaya', '03121112233', 'Selim', true));
  insert into ids values ('dc2', api.admin_save_dealer(null, 'contracted', 'İstanbul Anlaşmalı Ekspertiz', 34::smallint, null, 'Beşiktaş', '02121112233', 'Kemal', true));
  assert (api.admin_list_dealers() ->> 'total')::int = 3;
  perform api.admin_set_dealer_active((select id from ids where name='dc1'), false);
  assert (api.admin_list_dealers(null, null, false) ->> 'total')::int = 1, 'pasif bayi süzgeci';
  perform api.admin_set_dealer_active((select id from ids where name='dc1'), true);
end $$;
reset role;
insert into ids select 'dfr', id from expertise.dealers where user_id = (select id from ids where name='d1');

-- 6) Talep panosu
update expertise.packages set price = 1000 where is_default;
select finance.credit_wallet('00000000-0000-0000-0000-0000000000f1', 5000, 'test:topup:f1');
create or replace function public.t_new_req(p_dealer uuid, p_city smallint, p_plate text default '34ABC123') returns uuid
language plpgsql as $f$
declare b int; m int;
begin
  select m2.brand_id, m2.id into b, m from core.models m2 join core.brands br on br.id = m2.brand_id where br.name = 'Toyota' and m2.name = 'Corolla' limit 1;
  return api.create_expertise_request(null, p_dealer, p_city, null, 'Atatürk Mah. Gül Sk. No:3 Kadıköy', b, m, 2018::smallint, 85000, p_plate,
                                       'Ahmet Sahip', '0532 111 22 33', 'Test Üye', '0533 444 55 66', 'Test notu', p_ack => true);
end $f$;
grant execute on function public.t_new_req(uuid, smallint, text) to authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000f1');
do $$ begin insert into ids values ('r1', public.t_new_req((select id from ids where name='dc2'), 34::smallint)); end $$;
reset role;

select pg_temp.as_user('00000000-0000-0000-0000-0000000000f3');
do $$ declare j jsonb; r uuid := (select id from ids where name='r1'); s jsonb; begin
  j := api.admin_expertise_board('pending_approval');
  assert (j ->> 'total')::int = 1 and (j -> 'counts' ->> 'pending_approval')::int = 1;
  assert j -> 'items' -> 0 ->> 'car_city' is not null and j -> 'items' -> 0 ->> 'dealer' = 'İstanbul Anlaşmalı Ekspertiz', 'il ve bayi adı';
  assert not (j -> 'items' -> 0 ? 'plate'), 'listede plaka yok';
  assert (api.admin_expertise_board(null, null, (select code from expertise.requests where id = r)) ->> 'total')::int = 1, 'kod araması';
  assert (api.admin_expertise_board(null, null, '34ABC123') ->> 'total')::int = 1, 'plaka araması';
  assert (api.admin_expertise_board(null, 6::smallint) ->> 'total')::int = 0, 'il süzgeci';
  -- vale atamadan önce onay gerekir
  begin perform api.admin_assign_valet(r, (select id from ids where name='v1')); raise exception 'onaysız vale atandı';
  exception when no_data_found then null; end;
  perform api.admin_approve_expertise_request(r);
  -- öneri: yalnızca aracın ilindeki (34) vale
  s := api.admin_suggest_valets(r);
  assert jsonb_array_length(s) = 1 and s -> 0 ->> 'full_name' = 'Ali Vale Test', 'yalnızca İstanbul valesi';
  -- bayi önerisi: aracın ilindeki bayiler önde
  s := api.admin_suggest_dealers(r);
  assert jsonb_array_length(s) = 3, 'üç aktif bayi';
  assert (s -> 0 ->> 'same_city')::boolean and (s -> 1 ->> 'same_city')::boolean and not (s -> 2 ->> 'same_city')::boolean, 'aynı il önde';
  assert exists (select 1 from jsonb_array_elements(s) e where (e ->> 'current')::boolean and e ->> 'name' = 'İstanbul Anlaşmalı Ekspertiz');
  perform api.admin_assign_valet(r, (select id from ids where name='v1'));
  begin perform api.admin_assign_valet(r, (select id from ids where name='v2')); raise exception 'başka ilin valesi atandı';
  exception when invalid_parameter_value then null; end;
end $$;
reset role;

-- 7) Bayi değiştirme
select pg_temp.as_user('00000000-0000-0000-0000-0000000000f3');
do $$ declare r uuid := (select id from ids where name='r1'); begin
  begin perform api.admin_assign_dealer(r, (select id from ids where name='dfr'), 'kısa'); raise exception 'kısa gerekçe';
  exception when invalid_parameter_value then null; end;
  begin perform api.admin_assign_dealer(r, (select id from ids where name='dc2'), 'Aynı bayiye çevirme'); raise exception 'aynı bayi';
  exception when invalid_parameter_value then null; end;
  perform api.admin_assign_dealer(r, (select id from ids where name='dfr'), 'Anlaşmalı bayi dolu, merkez bayiye alındı');
  assert (select dealer_id from expertise.requests where id = r) = (select id from ids where name='dfr');
  assert (select dealer_kind from expertise.requests where id = r) = 'franchise';
  assert (select status from expertise.requests where id = r) = 'assigned', 'durum değişmez';
  assert (select total_price from expertise.requests where id = r) = 1000, 'ücret değişmez';
  perform api.admin_set_dealer_active((select id from ids where name='dc1'), false);
  begin perform api.admin_assign_dealer(r, (select id from ids where name='dc1'), 'Pasif bayiye atama denemesi'); raise exception 'pasif bayiye atandı';
  exception when no_data_found then null; end;
end $$;
reset role;
-- araç teslim alındıktan sonra bayi değişmez
update expertise.requests set status = 'picked_up' where id = (select id from ids where name='r1');
select pg_temp.as_user('00000000-0000-0000-0000-0000000000f3');
do $$ begin
  begin perform api.admin_assign_dealer((select id from ids where name='r1'), (select id from ids where name='dc2'), 'Teslim sonrası değişiklik');
    raise exception 'teslim sonrası bayi değişti';
  exception when invalid_parameter_value then null; end;
end $$;
reset role;

-- 8) Hareket geçmişi ve iş takibi
select pg_temp.as_user('00000000-0000-0000-0000-0000000000f3');
do $$ declare t jsonb; r uuid := (select id from ids where name='r1'); begin
  t := api.admin_expertise_timeline(r);
  assert jsonb_array_length(t -> 'events') >= 3, 'oluşturma, onay, atama, bayi değişimi kayıtları';
  assert exists (select 1 from jsonb_array_elements(t -> 'events') e where e ->> 'note' like 'Bayi değişti:%'), 'bayi değişimi notu';
  assert exists (select 1 from jsonb_array_elements(t -> 'events') e where e ->> 'actor_role' = 'admin'), 'yönetici işlemi işaretli';
  assert (t ->> 'photo_count')::int = 0 and (t ->> 'message_count')::int = 0;
  assert jsonb_array_length(api.admin_valet_jobs((select id from ids where name='v1'))) = 1, 'valenin işi';
  assert jsonb_array_length(api.admin_valet_jobs((select id from ids where name='v2'))) = 0;
  assert jsonb_array_length(api.admin_dealer_jobs((select id from ids where name='dfr'))) = 1, 'bayinin işi';
  assert (api.admin_list_valets('ali.vale') -> 'items' -> 0 ->> 'open_jobs')::int = 1, 'açık iş sayısı';
  assert (api.admin_list_dealers('bayi.kadikoy') -> 'items' -> 0 ->> 'open_jobs')::int = 1;
  begin perform api.admin_expertise_timeline(gen_random_uuid()); raise exception 'olmayan talep';
  exception when no_data_found then null; end;
end $$;
reset role;

-- 9) Erişim: yeni tablo istemciye kapalı; iç işlevler kapalı
do $$ begin
  assert (select relrowsecurity from pg_class where oid = 'expertise.partner_logins'::regclass), 'RLS açık';
  assert not has_table_privilege('authenticated', 'expertise.partner_logins', 'select'), 'tablo erişimi yok';
  assert not has_function_privilege('anon', 'api.admin_expertise_board(text, smallint, text, int, int)', 'execute');
  assert not has_function_privilege('anon', 'api.admin_activate_valet(uuid, text, text, text)', 'execute');
  assert not has_function_privilege('authenticated', 'expertise._create_partner_login(text, text, text, text)', 'execute');
  assert not has_function_privilege('authenticated', 'core._partner_email(text)', 'execute');
end $$;

rollback;
\echo '0030 testleri tamam'
