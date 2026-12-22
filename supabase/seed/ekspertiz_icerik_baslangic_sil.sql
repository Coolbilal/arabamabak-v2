-- Başlangıç içerik listesini geri alır: yalnızca HİÇBİR pakete bağlı olmayan maddeler ve boşalan gruplar silinir.
begin;
delete from expertise.items i where not exists (select 1 from expertise.package_items p where p.item_id = i.id)
  and i.group_id in (select id from expertise.item_groups where name in ('Motor ve mekanik', 'Şanzıman ve aktarma', 'Fren, süspansiyon ve direksiyon', 'Kaporta ve boya', 'İç mekan ve donanım', 'Elektrik ve elektronik', 'Lastik ve jant', 'Yol testi ve belgeler'));
delete from expertise.item_groups g where not exists (select 1 from expertise.items i where i.group_id = g.id)
  and g.name in ('Motor ve mekanik', 'Şanzıman ve aktarma', 'Fren, süspansiyon ve direksiyon', 'Kaporta ve boya', 'İç mekan ve donanım', 'Elektrik ve elektronik', 'Lastik ve jant', 'Yol testi ve belgeler');
commit;
