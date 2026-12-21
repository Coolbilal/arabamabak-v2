-- alt_model_baslangic.sql ile eklenen alt modelleri geri alır (yalnızca bu listedeki modellerin alt modelleri).
-- Dikkat: admin sonradan eklediği alt modelleri de bu modellerde siler. Gerekirse önce kontrol edin.
begin;
delete from core.sub_models s using core.models m, core.brands b
where s.model_id = m.id and b.id = m.brand_id and m.vehicle_type = 'otomobil'
  and (b.name, m.name) in (('Renault','Clio'),('Renault','Megane'),('Fiat','Egea'),('Toyota','Corolla'),
    ('Volkswagen','Passat'),('Volkswagen','Polo'),('Ford','Focus'),('Opel','Astra'),('Honda','Civic'),
    ('Hyundai','i20'),('Hyundai','Accent Blue'),('Hyundai','i30'),('Hyundai','Elantra'));
commit;
