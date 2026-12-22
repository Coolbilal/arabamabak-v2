-- Ekspertiz paket içerikleri: ÖRNEK BAŞLANGIÇ LİSTESİ (migration DEĞİL; kullanıcı onayıyla elle çalıştırılır)
-- Paketlere BAĞLANMAZ: hangi pakette hangi maddenin olacağını admin kutucukla işaretler.
-- Tekrar çalıştırmak güvenlidir (aynı ad varsa atlanır). Geri alma: ekspertiz_icerik_baslangic_sil.sql
begin;
insert into expertise.item_groups (name, sort_order) values ('Motor ve mekanik', 10) on conflict (lower(name)) do nothing;
insert into expertise.items (group_id, name, sort_order)
select g.id, v.name, v.so from expertise.item_groups g, (values
  ('Motor sesi ve çalışma kontrolü', 10),
  ('Yağ, su ve sıvı kaçak kontrolü', 20),
  ('Soğutma sistemi kontrolü', 30),
  ('Egzoz ve duman kontrolü', 40),
  ('Turbo kontrolü', 50),
  ('Triger ve kayış görsel kontrolü', 60),
  ('Akü ve şarj sistemi testi', 70)) as v(name, so)
where lower(g.name) = lower('Motor ve mekanik')
on conflict (group_id, lower(name)) do nothing;
insert into expertise.item_groups (name, sort_order) values ('Şanzıman ve aktarma', 20) on conflict (lower(name)) do nothing;
insert into expertise.items (group_id, name, sort_order)
select g.id, v.name, v.so from expertise.item_groups g, (values
  ('Şanzıman geçiş kontrolü', 10),
  ('Debriyaj kontrolü', 20),
  ('Diferansiyel ve aks kontrolü', 30),
  ('Dört çeker sistem kontrolü', 40)) as v(name, so)
where lower(g.name) = lower('Şanzıman ve aktarma')
on conflict (group_id, lower(name)) do nothing;
insert into expertise.item_groups (name, sort_order) values ('Fren, süspansiyon ve direksiyon', 30) on conflict (lower(name)) do nothing;
insert into expertise.items (group_id, name, sort_order)
select g.id, v.name, v.so from expertise.item_groups g, (values
  ('Fren diski ve balata kontrolü', 10),
  ('Fren hidroliği kontrolü', 20),
  ('Ön süspansiyon kontrolü', 30),
  ('Arka süspansiyon kontrolü', 40),
  ('Amortisör kontrolü', 50),
  ('Direksiyon boşluğu ve servo kontrolü', 60),
  ('Rot ve rotil kontrolü', 70)) as v(name, so)
where lower(g.name) = lower('Fren, süspansiyon ve direksiyon')
on conflict (group_id, lower(name)) do nothing;
insert into expertise.item_groups (name, sort_order) values ('Kaporta ve boya', 40) on conflict (lower(name)) do nothing;
insert into expertise.items (group_id, name, sort_order)
select g.id, v.name, v.so from expertise.item_groups g, (values
  ('Boya kalınlığı ölçümü', 10),
  ('Değişen ve boyalı parça tespiti', 20),
  ('Şasi ve podye kontrolü', 30),
  ('Tavan ve direk kontrolü', 40),
  ('Tampon ve çamurluk kontrolü', 50),
  ('Cam ve far kontrolü', 60),
  ('Hasar ve çarpışma izi kontrolü', 70)) as v(name, so)
where lower(g.name) = lower('Kaporta ve boya')
on conflict (group_id, lower(name)) do nothing;
insert into expertise.item_groups (name, sort_order) values ('İç mekan ve donanım', 50) on conflict (lower(name)) do nothing;
insert into expertise.items (group_id, name, sort_order)
select g.id, v.name, v.so from expertise.item_groups g, (values
  ('Koltuk ve döşeme kontrolü', 10),
  ('Gösterge paneli ve uyarı lambaları', 20),
  ('Klima ve ısıtma kontrolü', 30),
  ('Elektrikli cam ve ayna kontrolü', 40),
  ('Multimedya ve ses sistemi kontrolü', 50),
  ('Kilometre uyumu kontrolü', 60),
  ('Hava yastığı uyarı kontrolü', 70)) as v(name, so)
where lower(g.name) = lower('İç mekan ve donanım')
on conflict (group_id, lower(name)) do nothing;
insert into expertise.item_groups (name, sort_order) values ('Elektrik ve elektronik', 60) on conflict (lower(name)) do nothing;
insert into expertise.items (group_id, name, sort_order)
select g.id, v.name, v.so from expertise.item_groups g, (values
  ('Arıza kodu (OBD) taraması', 10),
  ('Aydınlatma ve sinyal kontrolü', 20),
  ('Park sensörü ve kamera kontrolü', 30),
  ('Silecek ve yıkama sistemi kontrolü', 40)) as v(name, so)
where lower(g.name) = lower('Elektrik ve elektronik')
on conflict (group_id, lower(name)) do nothing;
insert into expertise.item_groups (name, sort_order) values ('Lastik ve jant', 70) on conflict (lower(name)) do nothing;
insert into expertise.items (group_id, name, sort_order)
select g.id, v.name, v.so from expertise.item_groups g, (values
  ('Lastik diş derinliği ve yaşı', 10),
  ('Jant hasar kontrolü', 20),
  ('Rot balans kontrolü', 30),
  ('Stepne ve kriko kontrolü', 40)) as v(name, so)
where lower(g.name) = lower('Lastik ve jant')
on conflict (group_id, lower(name)) do nothing;
insert into expertise.item_groups (name, sort_order) values ('Yol testi ve belgeler', 80) on conflict (lower(name)) do nothing;
insert into expertise.items (group_id, name, sort_order)
select g.id, v.name, v.so from expertise.item_groups g, (values
  ('Yol testi', 10),
  ('Fren testi', 20),
  ('Ruhsat ve şasi numarası kontrolü', 30),
  ('Tramer ve kayıt uyumu kontrolü', 40),
  ('Ekspertiz raporu (PDF)', 50)) as v(name, so)
where lower(g.name) = lower('Yol testi ve belgeler')
on conflict (group_id, lower(name)) do nothing;
commit;
