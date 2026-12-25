-- Başlangıç listesini geri alır: yalnızca hiçbir talepte kullanılmamış maddeleri ve boş kalan grupları siler.
delete from expertise.form_items i where not exists (select 1 from expertise.declarations d where d.item_id = i.id)
  and not exists (select 1 from expertise.differences f where f.item_id = i.id);
delete from expertise.form_groups g where not exists (select 1 from expertise.form_items i where i.group_id = g.id);
