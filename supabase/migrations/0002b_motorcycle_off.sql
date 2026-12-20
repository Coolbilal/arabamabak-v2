-- Motosiklet, UTV, ATV sınıfı da ticari gibi kapalı başlar; admin sonradan açar.
-- (Admin ekranı çağıracağı işlev: core.set_vehicle_type_flags)
do $$
declare v_old core.vehicle_types;
begin
  select * into v_old from core.vehicle_types where code = 'motorsiklet_utv_atv' for update;
  update core.vehicle_types set allow_auction = false, allow_free = false where code = 'motorsiklet_utv_atv';
  insert into core.audit_log (actor_id, action, entity, entity_id, old_value, new_value)
  values (null, 'vehicle_type.flags', 'vehicle_types', 'motorsiklet_utv_atv',
          jsonb_build_object('allow_auction', v_old.allow_auction, 'allow_free', v_old.allow_free),
          jsonb_build_object('allow_auction', false, 'allow_free', false));
end $$;
