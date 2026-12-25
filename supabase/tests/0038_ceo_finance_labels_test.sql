-- 0038 testi: üç CEO eyleminin grubu değişti, finans alanı eylemleri ve sayıları aynı
do $$
begin
  if (select count(*) from core.permission_actions where grp = 'Finans (CEO görünümü, yalnızca kendi illeri)') <> 3 then
    raise exception 'FAIL: CEO finans grubu 3 eylem olmalı';
  end if;
  if (select count(*) from core.permission_actions where area = 'finance') <> 9 then
    raise exception 'FAIL: finans alanı eylem sayısı değişti';
  end if;
  raise notice '0038 testleri tamam';
end $$;
