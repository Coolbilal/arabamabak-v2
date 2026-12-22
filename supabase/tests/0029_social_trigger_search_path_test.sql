-- 0029 testi: arama yolu sabit, tetikleyici davranışı değişmedi
do $$
declare cfg text[];
begin
  select proconfig into cfg from pg_proc p join pg_namespace n on n.oid = p.pronamespace
   where n.nspname = 'core' and p.proname = 'check_social_setting';
  if cfg is null or not exists (select 1 from unnest(cfg) c where c like 'search_path=%') then
    raise exception 'FAIL: arama yolu sabit değil';
  end if;
  begin
    update core.settings set value = '"http://x.com"'::jsonb where key = 'social.x';
    raise exception 'FAIL: http adresi kabul edildi';
  exception when invalid_parameter_value then null; end;
  update core.settings set value = '"https://x.com/arabamabak"'::jsonb where key = 'social.x';
  update core.settings set value = '""'::jsonb where key = 'social.x';
  raise notice '0029 testleri tamam';
end $$;
