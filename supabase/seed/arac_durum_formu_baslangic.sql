-- Araç Durum Formu başlangıç maddeleri (migration DEĞİL; onayla elle çalıştırılır). Tekrar çalıştırmak güvenli: aynı ad atlanır.
-- Admin panelinde Ekspertiz ayarları > Araç Durum Formu sekmesinden değiştirilir.
with g as (
  insert into expertise.form_groups (name, sort_order) values
    ('Kaza, hasar ve boya', 10), ('Mekanik ve arıza', 20), ('Kilometre, evrak ve kayıtlar', 30), ('Kullanım ve genel durum', 40)
  on conflict (lower(name)) do nothing returning id, name)
select count(*) from g;

insert into expertise.form_items (group_id, name, sort_order)
select g.id, x.name, x.ord from expertise.form_groups g join (values
  ('Kaza, hasar ve boya', 'Ağır hasar kaydı (pert) var mı', 10),
  ('Kaza, hasar ve boya', 'Kaza geçirdi mi', 20),
  ('Kaza, hasar ve boya', 'Tramer (hasar) kaydı var mı', 30),
  ('Kaza, hasar ve boya', 'Boyalı parça var mı', 40),
  ('Kaza, hasar ve boya', 'Lokal boyalı parça var mı', 50),
  ('Kaza, hasar ve boya', 'Değişen parça var mı', 60),
  ('Kaza, hasar ve boya', 'Tavan, direk ya da şasi hasarı var mı', 70),
  ('Kaza, hasar ve boya', 'Hava yastığı (airbag) açıldı mı', 80),
  ('Mekanik ve arıza', 'Motor arızası ya da yağ/su kaçağı var mı', 10),
  ('Mekanik ve arıza', 'Şanzıman arızası var mı', 20),
  ('Mekanik ve arıza', 'Fren ya da direksiyon sorunu var mı', 30),
  ('Mekanik ve arıza', 'Alt takım ya da süspansiyon sorunu var mı', 40),
  ('Mekanik ve arıza', 'Klima ya da ısıtma arızası var mı', 50),
  ('Mekanik ve arıza', 'Gösterge panelinde yanan arıza lambası var mı', 60),
  ('Mekanik ve arıza', 'Elektrik ya da elektronik arıza var mı', 70),
  ('Kilometre, evrak ve kayıtlar', 'Kilometre değişikliği ya da düşürme var mı', 10),
  ('Kilometre, evrak ve kayıtlar', 'Üzerinde haciz, rehin ya da takyidat var mı', 20),
  ('Kilometre, evrak ve kayıtlar', 'Ruhsattaki bilgilerden (renk, yakıt, motor) farklı bir durum var mı', 30),
  ('Kilometre, evrak ve kayıtlar', 'Sonradan LPG ya da yakıt dönüşümü yapıldı mı', 40),
  ('Kullanım ve genel durum', 'Sel, su basması ya da yangın geçirdi mi', 10),
  ('Kullanım ve genel durum', 'Taksi, kiralık ya da ticari kullanım geçmişi var mı', 20),
  ('Kullanım ve genel durum', 'Yetkili servis dışında ağır bakım/onarım yapıldı mı', 30),
  ('Kullanım ve genel durum', 'Alıcıya söylemediğin başka bir kusur ya da sorun var mı', 40)
) as x(grp, name, ord) on x.grp = g.name
on conflict (group_id, lower(name)) do nothing;
