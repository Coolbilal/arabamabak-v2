-- Alt model başlangıç listesi (migration DEĞİL; elle ve onayla çalıştırılır).
-- Kaynak: ikinci el ilan siteleri ve üretici fiyat listelerinde görülen motor + donanım adları.
-- Tam liste değildir; eksikler admin panelinden (toplu CSV) veya EİDS'ten gelir.
-- Tekrar çalıştırmak güvenlidir: aynı ad (harf duyarsız) zaten varsa atlanır.
begin;
insert into core.sub_models (model_id, name)
select m.id, v.name
from core.models m
join core.brands b on b.id = m.brand_id
cross join (values ('0.9 TCe Joy'),('1.0 SCe Joy'),('1.0 TCe Joy'),('1.0 TCe Touch'),('1.0 TCe Icon'),('1.0 TCe Evolution'),('1.0 TCe Techno Esprit Alpine'),('1.2 Icon'),('1.3 TCe Touch'),('1.4 RTA'),('1.5 dCi Expression'),('1.5 dCi Extreme Edition'),('1.5 dCi Icon'),('1.5 dCi Joy'),('1.5 dCi Touch'),('1.5 dCi SportTourer Joy'),('1.6 RTE')) as v(name)
where b.name = 'Renault' and m.name = 'Clio' and m.vehicle_type = 'otomobil'
  and not exists (select 1 from core.sub_models s where s.model_id = m.id and lower(s.name) = lower(v.name));
insert into core.sub_models (model_id, name)
select m.id, v.name
from core.models m
join core.brands b on b.id = m.brand_id
cross join (values ('1.3 TCe Icon'),('1.3 TCe Joy'),('1.3 TCe Joy Comfort'),('1.3 TCe Touch'),('1.4 Authentique'),('1.5 Blue dCi Icon'),('1.5 Blue dCi Joy'),('1.5 Blue dCi Joy Comfort'),('1.5 Blue dCi Touch'),('1.5 dCi Icon'),('1.5 dCi Touch'),('1.5 dCi Touch Plus'),('1.6 Dynamique'),('1.6 Expression'),('1.6 Joy'),('1.6 Touch')) as v(name)
where b.name = 'Renault' and m.name = 'Megane' and m.vehicle_type = 'otomobil'
  and not exists (select 1 from core.sub_models s where s.model_id = m.id and lower(s.name) = lower(v.name));
insert into core.sub_models (model_id, name)
select m.id, v.name
from core.models m
join core.brands b on b.id = m.brand_id
cross join (values ('1.3 Multijet Easy'),('1.3 Multijet Easy Plus'),('1.3 Multijet Urban'),('1.3 Multijet Urban Plus'),('1.4 Fire Easy'),('1.4 Fire Easy Plus'),('1.4 Fire Urban'),('1.4 Fire Urban Plus'),('1.4 Fire Lounge'),('1.4 Fire Mirror'),('1.6 E-Torq Urban'),('1.6 Multijet Easy'),('1.6 Multijet Urban'),('1.6 Multijet Lounge'),('1.6 Multijet Lounge Plus')) as v(name)
where b.name = 'Fiat' and m.name = 'Egea' and m.vehicle_type = 'otomobil'
  and not exists (select 1 from core.sub_models s where s.model_id = m.id and lower(s.name) = lower(v.name));
insert into core.sub_models (model_id, name)
select m.id, v.name
from core.models m
join core.brands b on b.id = m.brand_id
cross join (values ('1.33 Comfort'),('1.33 Life'),('1.4 D-4D Advance'),('1.4 D-4D Class'),('1.4 D-4D Comfort'),('1.4 D-4D Comfort Extra'),('1.4 D-4D Elegant'),('1.4 D-4D Life'),('1.4 D-4D Premium'),('1.4 D-4D Terra'),('1.4 D-4D Touch'),('1.5 Dream'),('1.5 Dream X-Pack'),('1.5 Flame X-Pack'),('1.5 Passion X-Pack'),('1.5 Vision Plus'),('1.6 Advance'),('1.6 GLi Special'),('1.6 Life'),('1.6 Terra'),('1.6 Vision'),('1.6 XL'),('1.6 XLi'),('1.8 Hybrid Dream'),('1.8 Hybrid Dream X-Pack'),('1.8 Hybrid Flame'),('1.8 Hybrid Flame X-Pack')) as v(name)
where b.name = 'Toyota' and m.name = 'Corolla' and m.vehicle_type = 'otomobil'
  and not exists (select 1 from core.sub_models s where s.model_id = m.id and lower(s.name) = lower(v.name));
insert into core.sub_models (model_id, name)
select m.id, v.name
from core.models m
join core.brands b on b.id = m.brand_id
cross join (values ('1.4 TSi Comfortline'),('1.4 TSi Trendline'),('1.4 TSi BlueMotion Comfortline'),('1.4 TSi BlueMotion Highline'),('1.4 TSi BlueMotion Trendline'),('1.5 TSi Business'),('1.5 TSi Elegance'),('1.5 TSi Impression'),('1.6 Comfortline'),('1.6 Trendline'),('1.6 TDi BlueMotion Comfortline'),('1.6 TDi BlueMotion Highline'),('1.6 TDi BlueMotion Impression'),('1.6 TDi BlueMotion Trendline'),('1.8 Trendline'),('2.0 TDi Comfortline'),('2.0 TDi Highline'),('2.0 TDi BlueMotion Comfortline'),('2.0 TDi BlueMotion Highline')) as v(name)
where b.name = 'Volkswagen' and m.name = 'Passat' and m.vehicle_type = 'otomobil'
  and not exists (select 1 from core.sub_models s where s.model_id = m.id and lower(s.name) = lower(v.name));
insert into core.sub_models (model_id, name)
select m.id, v.name
from core.models m
join core.brands b on b.id = m.brand_id
cross join (values ('1.0 Life'),('1.0 Trendline'),('1.0 TSi Comfortline'),('1.0 TSi Highline'),('1.0 TSi Life'),('1.2 TDi BlueMotion'),('1.2 TDi Trendline'),('1.2 TSi Comfortline'),('1.4 Comfortline'),('1.4 Trendline'),('1.4 TDi Comfortline'),('1.4 TDi Trendline'),('1.6 TDi Comfortline'),('1.6 TDi Trendline')) as v(name)
where b.name = 'Volkswagen' and m.name = 'Polo' and m.vehicle_type = 'otomobil'
  and not exists (select 1 from core.sub_models s where s.model_id = m.id and lower(s.name) = lower(v.name));
insert into core.sub_models (model_id, name)
select m.id, v.name
from core.models m
join core.brands b on b.id = m.brand_id
cross join (values ('1.0 EcoBoost Active Stil'),('1.0 EcoBoost Active X'),('1.0 EcoBoost Titanium Stil'),('1.0 EcoBoost Titanium X'),('1.0 GTDi Style'),('1.5 EcoBlue Titanium Stil'),('1.5 EcoBlue Titanium X'),('1.5 EcoBlue Trend X'),('1.5 TDCi Style'),('1.5 TDCi Titanium'),('1.5 TDCi Trend X'),('1.6 Comfort'),('1.6 Ghia'),('1.6 TDCi Collection'),('1.6 TDCi Ghia'),('1.6 TDCi Style'),('1.6 TDCi Titanium'),('1.6 TDCi Titanium X'),('1.6 TDCi Trend'),('1.6 TDCi Trend X'),('1.6 Ti-VCT Style'),('1.6 Ti-VCT Titanium'),('1.6 Ti-VCT Trend X')) as v(name)
where b.name = 'Ford' and m.name = 'Focus' and m.vehicle_type = 'otomobil'
  and not exists (select 1 from core.sub_models s where s.model_id = m.id and lower(s.name) = lower(v.name));
insert into core.sub_models (model_id, name)
select m.id, v.name
from core.models m
join core.brands b on b.id = m.brand_id
cross join (values ('1.3 CDTI Edition Plus'),('1.3 CDTI Enjoy'),('1.3 CDTI Enjoy 111.Yıl'),('1.3 CDTI Enjoy Elegance'),('1.3 CDTI Essentia'),('1.3 CDTI Essentia Konfor'),('1.3 CDTI Sport'),('1.3 CDTI ecoFLEX Sport'),('1.4 T Edition Plus'),('1.4 T Sport'),('1.5 D Edition'),('1.6 CD'),('1.6 Edition'),('1.6 Edition Plus'),('1.6 Elegance'),('1.6 Enjoy'),('1.6 Enjoy Elegance'),('1.6 Enjoy Plus'),('1.6 Essentia'),('1.6 CDTI Cosmo'),('1.6 CDTI Design'),('1.6 CDTI Dynamic'),('1.6 CDTI Edition'),('1.6 CDTI Edition Plus'),('1.6 CDTI Enjoy'),('1.6 CDTI Enjoy Active'),('1.6 CDTI Sport')) as v(name)
where b.name = 'Opel' and m.name = 'Astra' and m.vehicle_type = 'otomobil'
  and not exists (select 1 from core.sub_models s where s.model_id = m.id and lower(s.name) = lower(v.name));
insert into core.sub_models (model_id, name)
select m.id, v.name
from core.models m
join core.brands b on b.id = m.brand_id
cross join (values ('1.4 S'),('1.5 i-VTEC Eco Elegance'),('1.5 i-VTEC Eco Executive Plus'),('1.5 i-VTEC Eco Premium'),('1.5 i-VTEC Elegance'),('1.5 i-VTEC Elegance Plus'),('1.5 i-VTEC Executive Plus'),('1.5 i-VTEC RS'),('1.5 i-VTEC Sport'),('1.5 VTEC Elegance'),('1.5 VTEC RS'),('1.6i DTEC Elegance'),('1.6i VTEC Dream'),('1.6i VTEC Eco Elegance'),('1.6i VTEC Eco Executive'),('1.6i VTEC Eco Premium'),('1.6i VTEC Elegance'),('1.6i VTEC Executive'),('1.6i VTEC Premium')) as v(name)
where b.name = 'Honda' and m.name = 'Civic' and m.vehicle_type = 'otomobil'
  and not exists (select 1 from core.sub_models s where s.model_id = m.id and lower(s.name) = lower(v.name));
insert into core.sub_models (model_id, name)
select m.id, v.name
from core.models m
join core.brands b on b.id = m.brand_id
cross join (values ('1.0 T-GDI Elite'),('1.0 T-GDI Jump'),('1.0 T-GDI Style'),('1.2 D-CVVT Jump'),('1.2 MPI Elite'),('1.2 MPI Jump'),('1.2 MPI Style'),('1.4 CRDi Elite'),('1.4 CRDi Jump'),('1.4 CRDi Style'),('1.4 CVVT Jump'),('1.4 MPI Elite'),('1.4 MPI Elite Smart'),('1.4 MPI Jump'),('1.4 MPI Style'),('1.4 MPI Style Plus')) as v(name)
where b.name = 'Hyundai' and m.name = 'i20' and m.vehicle_type = 'otomobil'
  and not exists (select 1 from core.sub_models s where s.model_id = m.id and lower(s.name) = lower(v.name));
insert into core.sub_models (model_id, name)
select m.id, v.name
from core.models m
join core.brands b on b.id = m.brand_id
cross join (values ('1.6 CRDI Biz'),('1.6 CRDI Mode Plus')) as v(name)
where b.name = 'Hyundai' and m.name = 'Accent Blue' and m.vehicle_type = 'otomobil'
  and not exists (select 1 from core.sub_models s where s.model_id = m.id and lower(s.name) = lower(v.name));
insert into core.sub_models (model_id, name)
select m.id, v.name
from core.models m
join core.brands b on b.id = m.brand_id
cross join (values ('1.6 CRDi Elite')) as v(name)
where b.name = 'Hyundai' and m.name = 'i30' and m.vehicle_type = 'otomobil'
  and not exists (select 1 from core.sub_models s where s.model_id = m.id and lower(s.name) = lower(v.name));
insert into core.sub_models (model_id, name)
select m.id, v.name
from core.models m
join core.brands b on b.id = m.brand_id
cross join (values ('1.6 CRDi Style')) as v(name)
where b.name = 'Hyundai' and m.name = 'Elantra' and m.vehicle_type = 'otomobil'
  and not exists (select 1 from core.sub_models s where s.model_id = m.id and lower(s.name) = lower(v.name));
commit;
