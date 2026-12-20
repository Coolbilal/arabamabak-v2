-- =====================================================================
-- 0002 COĞRAFYA VE KATALOG
-- İl, ilçe, araç türü, marka, model, seçenek listeleri, il bazlı hizmet anahtarı.
-- Ayrıca 0001'deki üç işlevin arama yolu sabitlenir (güvenlik denetimi önerisi).
-- Tasarım belgesi: bölüm 3 ve 12.
-- =====================================================================

alter function core.prevent_mutation() set search_path = pg_catalog, pg_temp;
alter function core.touch_updated_at() set search_path = pg_catalog, pg_temp;
alter function core.is_aal2()          set search_path = pg_catalog, pg_temp;

-- ---------- Tablolar ----------
create table core.cities (
  id          smallint primary key check (id between 1 and 81),   -- plaka kodu
  name        text not null unique,
  name_from   text not null,                                      -- "Ankara'dan"
  sort_order  smallint not null
);

create table core.districts (
  id       int generated always as identity primary key,
  city_id  smallint not null references core.cities(id),
  name     text not null,
  unique (city_id, name)
);
create index districts_city_idx on core.districts (city_id);

alter table core.profiles
  add column city_id     smallint references core.cities(id),
  add column district_id int      references core.districts(id);

create table core.city_service_flags (
  city_id    smallint not null references core.cities(id),
  service    text not null check (service in ('expertise')),
  enabled    boolean not null default false,
  updated_at timestamptz not null default now(),
  updated_by uuid references core.profiles(id),
  primary key (city_id, service)
);

create table core.vehicle_types (
  code           text primary key,
  label          text not null,
  sort_order     smallint not null,
  allow_auction  boolean not null default true,   -- bu sınıf açık artırma ilanı verebilir mi
  allow_free     boolean not null default true    -- bu sınıf ücretsiz ilan verebilir mi
);

create table core.brands (
  id    int generated always as identity primary key,
  name  text not null unique
);

create table core.brand_vehicle_types (
  brand_id     int  not null references core.brands(id) on delete cascade,
  vehicle_type text not null references core.vehicle_types(code),
  primary key (brand_id, vehicle_type)
);

create table core.models (
  id            int generated always as identity primary key,
  brand_id      int  not null references core.brands(id) on delete cascade,
  vehicle_type  text not null references core.vehicle_types(code),
  name          text not null,
  unique (brand_id, vehicle_type, name),
  foreign key (brand_id, vehicle_type) references core.brand_vehicle_types (brand_id, vehicle_type)
);
create index models_brand_idx on core.models (brand_id, vehicle_type);

create table core.sub_models (
  id        int generated always as identity primary key,
  model_id  int  not null references core.models(id) on delete cascade,
  name      text not null,
  unique (model_id, name)
);

create table core.catalog_options (
  group_key   text not null,
  code        text not null,
  label       text not null,
  sort_order  int  not null default 0,
  is_active   boolean not null default true,
  primary key (group_key, code)
);

-- ---------- Veriler ----------
insert into core.vehicle_types (code, label, sort_order, allow_auction, allow_free) values
  ('otomobil', 'Otomobil', 1, true, true),
  ('suv_pickup', 'SUV ve Pickup', 2, true, true),
  ('elektrikli', 'Elektrikli', 3, true, true),
  ('minivan_panelvan', 'Minivan ve Panelvan', 4, true, true),
  ('ticari', 'Ticari (Kamyon, Çekici, Otobüs)', 5, false, false),
  ('motorsiklet_utv_atv', 'Motosiklet, UTV, ATV', 6, true, true);

insert into core.cities (id, name, name_from, sort_order) values
  (1, 'Adana', 'Adana''dan', 1),
  (2, 'Adıyaman', 'Adıyaman''dan', 2),
  (3, 'Afyonkarahisar', 'Afyonkarahisar''dan', 3),
  (4, 'Ağrı', 'Ağrı''dan', 4),
  (5, 'Amasya', 'Amasya''dan', 5),
  (6, 'Ankara', 'Ankara''dan', 6),
  (7, 'Antalya', 'Antalya''dan', 7),
  (8, 'Artvin', 'Artvin''den', 8),
  (9, 'Aydın', 'Aydın''dan', 9),
  (10, 'Balıkesir', 'Balıkesir''den', 10),
  (11, 'Bilecik', 'Bilecik''ten', 11),
  (12, 'Bingöl', 'Bingöl''den', 12),
  (13, 'Bitlis', 'Bitlis''ten', 13),
  (14, 'Bolu', 'Bolu''dan', 14),
  (15, 'Burdur', 'Burdur''dan', 15),
  (16, 'Bursa', 'Bursa''dan', 16),
  (17, 'Çanakkale', 'Çanakkale''den', 17),
  (18, 'Çankırı', 'Çankırı''dan', 18),
  (19, 'Çorum', 'Çorum''dan', 19),
  (20, 'Denizli', 'Denizli''den', 20),
  (21, 'Diyarbakır', 'Diyarbakır''dan', 21),
  (22, 'Edirne', 'Edirne''den', 22),
  (23, 'Elazığ', 'Elazığ''dan', 23),
  (24, 'Erzincan', 'Erzincan''dan', 24),
  (25, 'Erzurum', 'Erzurum''dan', 25),
  (26, 'Eskişehir', 'Eskişehir''den', 26),
  (27, 'Gaziantep', 'Gaziantep''ten', 27),
  (28, 'Giresun', 'Giresun''dan', 28),
  (29, 'Gümüşhane', 'Gümüşhane''den', 29),
  (30, 'Hakkari', 'Hakkari''den', 30),
  (31, 'Hatay', 'Hatay''dan', 31),
  (32, 'Isparta', 'Isparta''dan', 32),
  (33, 'Mersin', 'Mersin''den', 33),
  (34, 'İstanbul', 'İstanbul''dan', 34),
  (35, 'İzmir', 'İzmir''den', 35),
  (36, 'Kars', 'Kars''tan', 36),
  (37, 'Kastamonu', 'Kastamonu''dan', 37),
  (38, 'Kayseri', 'Kayseri''den', 38),
  (39, 'Kırklareli', 'Kırklareli''den', 39),
  (40, 'Kırşehir', 'Kırşehir''den', 40),
  (41, 'Kocaeli', 'Kocaeli''den', 41),
  (42, 'Konya', 'Konya''dan', 42),
  (43, 'Kütahya', 'Kütahya''dan', 43),
  (44, 'Malatya', 'Malatya''dan', 44),
  (45, 'Manisa', 'Manisa''dan', 45),
  (46, 'Kahramanmaraş', 'Kahramanmaraş''tan', 46),
  (47, 'Mardin', 'Mardin''den', 47),
  (48, 'Muğla', 'Muğla''dan', 48),
  (49, 'Muş', 'Muş''tan', 49),
  (50, 'Nevşehir', 'Nevşehir''den', 50),
  (51, 'Niğde', 'Niğde''den', 51),
  (52, 'Ordu', 'Ordu''dan', 52),
  (53, 'Rize', 'Rize''den', 53),
  (54, 'Sakarya', 'Sakarya''dan', 54),
  (55, 'Samsun', 'Samsun''dan', 55),
  (56, 'Siirt', 'Siirt''ten', 56),
  (57, 'Sinop', 'Sinop''tan', 57),
  (58, 'Sivas', 'Sivas''tan', 58),
  (59, 'Tekirdağ', 'Tekirdağ''dan', 59),
  (60, 'Tokat', 'Tokat''tan', 60),
  (61, 'Trabzon', 'Trabzon''dan', 61),
  (62, 'Tunceli', 'Tunceli''den', 62),
  (63, 'Şanlıurfa', 'Şanlıurfa''dan', 63),
  (64, 'Uşak', 'Uşak''tan', 64),
  (65, 'Van', 'Van''dan', 65),
  (66, 'Yozgat', 'Yozgat''tan', 66),
  (67, 'Zonguldak', 'Zonguldak''tan', 67),
  (68, 'Aksaray', 'Aksaray''dan', 68),
  (69, 'Bayburt', 'Bayburt''tan', 69),
  (70, 'Karaman', 'Karaman''dan', 70),
  (71, 'Kırıkkale', 'Kırıkkale''den', 71),
  (72, 'Batman', 'Batman''dan', 72),
  (73, 'Şırnak', 'Şırnak''tan', 73),
  (74, 'Bartın', 'Bartın''dan', 74),
  (75, 'Ardahan', 'Ardahan''dan', 75),
  (76, 'Iğdır', 'Iğdır''dan', 76),
  (77, 'Yalova', 'Yalova''dan', 77),
  (78, 'Karabük', 'Karabük''ten', 78),
  (79, 'Kilis', 'Kilis''ten', 79),
  (80, 'Osmaniye', 'Osmaniye''den', 80),
  (81, 'Düzce', 'Düzce''den', 81);

insert into core.city_service_flags (city_id, service)
select id, 'expertise' from core.cities;

insert into core.districts (city_id, name)
select c.id, unnest(d.names)
from (values
  (1, array['Aladağ', 'Ceyhan', 'Çukurova', 'Feke', 'İmamoğlu', 'Karaisalı', 'Karataş', 'Kozan', 'Pozantı', 'Saimbeyli', 'Sarıçam', 'Seyhan', 'Tufanbeyli', 'Yumurtalık', 'Yüreğir']),
  (2, array['Besni', 'Çelikhan', 'Gerger', 'Gölbaşı', 'Kahta', 'Merkez', 'Samsat', 'Sincik', 'Tut']),
  (3, array['Başmakçı', 'Bayat', 'Bolvadin', 'Çay', 'Çobanlar', 'Dazkırı', 'Dinar', 'Emirdağ', 'Evciler', 'Hocalar', 'İhsaniye', 'İscehisar', 'Kızılören', 'Merkez', 'Sandıklı', 'Sinanpaşa', 'Şuhut', 'Sultandağı']),
  (4, array['Diyadin', 'Doğubayazıt', 'Eleşkirt', 'Hamur', 'Merkez', 'Patnos', 'Taşlıçay', 'Tutak']),
  (5, array['Göynücek', 'Gümüşhacıköy', 'Hamamözü', 'Merkez', 'Merzifon', 'Suluova', 'Taşova']),
  (6, array['Akyurt', 'Altındağ', 'Ayaş', 'Bala', 'Beypazarı', 'Çamlıdere', 'Çankaya', 'Çubuk', 'Elmadağ', 'Etimesgut', 'Evren', 'Gölbaşı', 'Güdül', 'Haymana', 'Kahramankazan', 'Kalecik', 'Keçiören', 'Kızılcahamam', 'Mamak', 'Nallıhan', 'Polatlı', 'Pursaklar', 'Şereflikoçhisar', 'Sincan', 'Yenimahalle']),
  (7, array['Akseki', 'Aksu', 'Alanya', 'Demre', 'Döşemealtı', 'Elmalı', 'Finike', 'Gazipaşa', 'Gündoğmuş', 'İbradı', 'Kaş', 'Kemer', 'Kepez', 'Konyaaltı', 'Korkuteli', 'Kumluca', 'Manavgat', 'Muratpaşa', 'Serik']),
  (8, array['Ardanuç', 'Arhavi', 'Borçka', 'Hopa', 'Kemalpaşa', 'Merkez', 'Murgul', 'Şavşat', 'Yusufeli']),
  (9, array['Bozdoğan', 'Buharkent', 'Çine', 'Didim', 'Efeler', 'Germencik', 'İncirliova', 'Karacasu', 'Karpuzlu', 'Koçarlı', 'Köşk', 'Kuşadası', 'Kuyucak', 'Nazilli', 'Söke', 'Sultanhisar', 'Yenipazar']),
  (10, array['Altıeylül', 'Ayvalık', 'Balya', 'Bandırma', 'Bigadiç', 'Burhaniye', 'Dursunbey', 'Edremit', 'Erdek', 'Gömeç', 'Gönen', 'Havran', 'İvrindi', 'Karesi', 'Kepsut', 'Manyas', 'Marmara', 'Savaştepe', 'Sındırgı', 'Susurluk']),
  (11, array['Bozüyük', 'Gölpazarı', 'İnhisar', 'Merkez', 'Osmaneli', 'Pazaryeri', 'Söğüt', 'Yenipazar']),
  (12, array['Adaklı', 'Genç', 'Karlıova', 'Kiğı', 'Merkez', 'Solhan', 'Yayladere', 'Yedisu']),
  (13, array['Adilcevaz', 'Ahlat', 'Güroymak', 'Hizan', 'Merkez', 'Mutki', 'Tatvan']),
  (14, array['Dörtdivan', 'Gerede', 'Göynük', 'Kıbrıscık', 'Mengen', 'Merkez', 'Mudurnu', 'Seben', 'Yeniçağa']),
  (15, array['Ağlasun', 'Altınyayla', 'Bucak', 'Çavdır', 'Çeltikçi', 'Gölhisar', 'Karamanlı', 'Kemer', 'Merkez', 'Tefenni', 'Yeşilova']),
  (16, array['Büyükorhan', 'Gemlik', 'Gürsu', 'Harmancık', 'İnegöl', 'İznik', 'Karacabey', 'Keles', 'Kestel', 'Mudanya', 'Mustafakemalpaşa', 'Nilüfer', 'Orhaneli', 'Orhangazi', 'Osmangazi', 'Yenişehir', 'Yıldırım']),
  (17, array['Ayvacık', 'Bayramiç', 'Biga', 'Bozcaada', 'Çan', 'Eceabat', 'Ezine', 'Gelibolu', 'Gökçeada', 'Lapseki', 'Merkez', 'Yenice']),
  (18, array['Atkaracalar', 'Bayramören', 'Çerkeş', 'Eldivan', 'Ilgaz', 'Kızılırmak', 'Korgun', 'Kurşunlu', 'Merkez', 'Orta', 'Şabanözü', 'Yapraklı']),
  (19, array['Alaca', 'Bayat', 'Boğazkale', 'Dodurga', 'İskilip', 'Kargı', 'Laçin', 'Mecitözü', 'Merkez', 'Oğuzlar', 'Ortaköy', 'Osmancık', 'Sungurlu', 'Uğurludağ']),
  (20, array['Acıpayam', 'Babadağ', 'Baklan', 'Bekilli', 'Beyağaç', 'Bozkurt', 'Buldan', 'Çal', 'Çameli', 'Çardak', 'Çivril', 'Güney', 'Honaz', 'Kale', 'Merkezefendi', 'Pamukkale', 'Sarayköy', 'Serinhisar', 'Tavas']),
  (21, array['Bağlar', 'Bismil', 'Çermik', 'Çınar', 'Çüngüş', 'Dicle', 'Eğil', 'Ergani', 'Hani', 'Hazro', 'Kayapınar', 'Kocaköy', 'Kulp', 'Lice', 'Silvan', 'Sur', 'Yenişehir']),
  (22, array['Enez', 'Havsa', 'İpsala', 'Keşan', 'Lalapaşa', 'Meriç', 'Merkez', 'Süloğlu', 'Uzunköprü']),
  (23, array['Ağın', 'Alacakaya', 'Arıcak', 'Baskil', 'Karakoçan', 'Keban', 'Kovancılar', 'Maden', 'Merkez', 'Palu', 'Sivrice']),
  (24, array['Çayırlı', 'İliç', 'Kemah', 'Kemaliye', 'Merkez', 'Otlukbeli', 'Refahiye', 'Tercan', 'Üzümlü']),
  (25, array['Aşkale', 'Aziziye', 'Çat', 'Hınıs', 'Horasan', 'İspir', 'Karaçoban', 'Karayazı', 'Köprüköy', 'Narman', 'Oltu', 'Olur', 'Palandöken', 'Pasinler', 'Pazaryolu', 'Şenkaya', 'Tekman', 'Tortum', 'Uzundere', 'Yakutiye']),
  (26, array['Alpu', 'Beylikova', 'Çifteler', 'Günyüzü', 'Han', 'İnönü', 'Mahmudiye', 'Mihalgazi', 'Mihalıççık', 'Odunpazarı', 'Sarıcakaya', 'Seyitgazi', 'Sivrihisar', 'Tepebaşı']),
  (27, array['Araban', 'İslahiye', 'Karkamış', 'Nizip', 'Nurdağı', 'Oğuzeli', 'Şahinbey', 'Şehitkamil', 'Yavuzeli']),
  (28, array['Alucra', 'Bulancak', 'Çamoluk', 'Çanakçı', 'Dereli', 'Doğankent', 'Espiye', 'Eynesil', 'Görele', 'Güce', 'Keşap', 'Merkez', 'Piraziz', 'Şebinkarahisar', 'Tirebolu', 'Yağlıdere']),
  (29, array['Kelkit', 'Köse', 'Kürtün', 'Merkez', 'Şiran', 'Torul']),
  (30, array['Çukurca', 'Derecik', 'Merkez', 'Şemdinli', 'Yüksekova']),
  (31, array['Altınözü', 'Antakya', 'Arsuz', 'Belen', 'Defne', 'Dörtyol', 'Erzin', 'Hassa', 'İskenderun', 'Kırıkhan', 'Kumlu', 'Payas', 'Reyhanlı', 'Samandağ', 'Yayladağı']),
  (32, array['Aksu', 'Atabey', 'Eğirdir', 'Gelendost', 'Gönen', 'Keçiborlu', 'Merkez', 'Şarkikaraağaç', 'Senirkent', 'Sütçüler', 'Uluborlu', 'Yalvaç', 'Yenişarbademli']),
  (33, array['Akdeniz', 'Anamur', 'Aydıncık', 'Bozyazı', 'Çamlıyayla', 'Erdemli', 'Gülnar', 'Mezitli', 'Mut', 'Silifke', 'Tarsus', 'Toroslar', 'Yenişehir']),
  (34, array['Adalar', 'Arnavutköy', 'Ataşehir', 'Avcılar', 'Bağcılar', 'Bahçelievler', 'Bakırköy', 'Başakşehir', 'Bayrampaşa', 'Beşiktaş', 'Beykoz', 'Beylikdüzü', 'Beyoğlu', 'Büyükçekmece', 'Çatalca', 'Çekmeköy', 'Esenler', 'Esenyurt', 'Eyüpsultan', 'Fatih', 'Gaziosmanpaşa', 'Güngören', 'Kadıköy', 'Kağıthane', 'Kartal', 'Küçükçekmece', 'Maltepe', 'Pendik', 'Sancaktepe', 'Sarıyer', 'Şile', 'Silivri', 'Şişli', 'Sultanbeyli', 'Sultangazi', 'Tuzla', 'Ümraniye', 'Üsküdar', 'Zeytinburnu']),
  (35, array['Aliağa', 'Balçova', 'Bayındır', 'Bayraklı', 'Bergama', 'Beydağ', 'Bornova', 'Buca', 'Çeşme', 'Çiğli', 'Dikili', 'Foça', 'Gaziemir', 'Güzelbahçe', 'Karabağlar', 'Karaburun', 'Karşıyaka', 'Kemalpaşa', 'Kınık', 'Kiraz', 'Konak', 'Menderes', 'Menemen', 'Narlıdere', 'Ödemiş', 'Seferihisar', 'Selçuk', 'Tire', 'Torbalı', 'Urla']),
  (36, array['Akyaka', 'Arpaçay', 'Digor', 'Kağızman', 'Merkez', 'Sarıkamış', 'Selim', 'Susuz']),
  (37, array['Abana', 'Ağlı', 'Araç', 'Azdavay', 'Bozkurt', 'Çatalzeytin', 'Cide', 'Daday', 'Devrekani', 'Doğanyurt', 'Hanönü', 'İhsangazi', 'İnebolu', 'Küre', 'Merkez', 'Pınarbaşı', 'Şenpazar', 'Seydiler', 'Taşköprü', 'Tosya']),
  (38, array['Akkışla', 'Bünyan', 'Develi', 'Felahiye', 'Hacılar', 'İncesu', 'Kocasinan', 'Melikgazi', 'Özvatan', 'Pınarbaşı', 'Sarıoğlan', 'Sarız', 'Talas', 'Tomarza', 'Yahyalı', 'Yeşilhisar']),
  (39, array['Babaeski', 'Demirköy', 'Kofçaz', 'Lüleburgaz', 'Merkez', 'Pehlivanköy', 'Pınarhisar', 'Vize']),
  (40, array['Akçakent', 'Akpınar', 'Boztepe', 'Çiçekdağı', 'Kaman', 'Merkez', 'Mucur']),
  (41, array['Başiskele', 'Çayırova', 'Darıca', 'Derince', 'Dilovası', 'Gebze', 'Gölcük', 'İzmit', 'Kandıra', 'Karamürsel', 'Kartepe', 'Körfez']),
  (42, array['Ahırlı', 'Akören', 'Akşehir', 'Altınekin', 'Beyşehir', 'Bozkır', 'Çeltik', 'Cihanbeyli', 'Çumra', 'Derbent', 'Derebucak', 'Doğanhisar', 'Emirgazi', 'Ereğli', 'Güneysınır', 'Hadim', 'Halkapınar', 'Hüyük', 'Ilgın', 'Kadınhanı', 'Karapınar', 'Karatay', 'Kulu', 'Meram', 'Sarayönü', 'Selçuklu', 'Seydişehir', 'Taşkent', 'Tuzlukçu', 'Yalıhüyük', 'Yunak']),
  (43, array['Altıntaş', 'Aslanapa', 'Çavdarhisar', 'Domaniç', 'Dumlupınar', 'Emet', 'Gediz', 'Hisarcık', 'Merkez', 'Pazarlar', 'Şaphane', 'Simav', 'Tavşanlı']),
  (44, array['Akçadağ', 'Arapgir', 'Arguvan', 'Battalgazi', 'Darende', 'Doğanşehir', 'Doğanyol', 'Hekimhan', 'Kale', 'Kuluncak', 'Pütürge', 'Yazıhan', 'Yeşilyurt']),
  (45, array['Ahmetli', 'Akhisar', 'Alaşehir', 'Demirci', 'Gölmarmara', 'Gördes', 'Kırkağaç', 'Köprübaşı', 'Kula', 'Salihli', 'Sarıgöl', 'Saruhanlı', 'Şehzadeler', 'Selendi', 'Soma', 'Turgutlu', 'Yunusemre']),
  (46, array['Afşin', 'Andırın', 'Çağlayancerit', 'Dulkadiroğlu', 'Ekinözü', 'Elbistan', 'Göksun', 'Nurhak', 'Onikişubat', 'Pazarcık', 'Türkoğlu']),
  (47, array['Artuklu', 'Dargeçit', 'Derik', 'Kızıltepe', 'Mazıdağı', 'Midyat', 'Nusaybin', 'Ömerli', 'Savur', 'Yeşilli']),
  (48, array['Bodrum', 'Dalaman', 'Datça', 'Fethiye', 'Kavaklıdere', 'Köyceğiz', 'Marmaris', 'Menteşe', 'Milas', 'Ortaca', 'Seydikemer', 'Ula', 'Yatağan']),
  (49, array['Bulanık', 'Hasköy', 'Korkut', 'Malazgirt', 'Merkez', 'Varto']),
  (50, array['Acıgöl', 'Avanos', 'Derinkuyu', 'Gülşehir', 'Hacıbektaş', 'Kozaklı', 'Merkez', 'Ürgüp']),
  (51, array['Altunhisar', 'Bor', 'Çamardı', 'Çiftlik', 'Merkez', 'Ulukışla']),
  (52, array['Akkuş', 'Altınordu', 'Aybastı', 'Çamaş', 'Çatalpınar', 'Çaybaşı', 'Fatsa', 'Gölköy', 'Gülyalı', 'Gürgentepe', 'İkizce', 'Kabadüz', 'Kabataş', 'Korgan', 'Kumru', 'Mesudiye', 'Perşembe', 'Ulubey', 'Ünye']),
  (53, array['Ardeşen', 'Çamlıhemşin', 'Çayeli', 'Derepazarı', 'Fındıklı', 'Güneysu', 'Hemşin', 'İkizdere', 'İyidere', 'Kalkandere', 'Merkez', 'Pazar']),
  (54, array['Adapazarı', 'Akyazı', 'Arifiye', 'Erenler', 'Ferizli', 'Geyve', 'Hendek', 'Karapürçek', 'Karasu', 'Kaynarca', 'Kocaali', 'Pamukova', 'Sapanca', 'Serdivan', 'Söğütlü', 'Taraklı']),
  (55, array['19 Mayıs', 'Alaçam', 'Asarcık', 'Atakum', 'Ayvacık', 'Bafra', 'Canik', 'Çarşamba', 'Havza', 'İlkadım', 'Kavak', 'Ladik', 'Salıpazarı', 'Tekkeköy', 'Terme', 'Vezirköprü', 'Yakakent']),
  (56, array['Baykan', 'Eruh', 'Kurtalan', 'Merkez', 'Pervari', 'Şirvan', 'Tillo']),
  (57, array['Ayancık', 'Boyabat', 'Dikmen', 'Durağan', 'Erfelek', 'Gerze', 'Merkez', 'Saraydüzü', 'Türkeli']),
  (58, array['Akıncılar', 'Altınyayla', 'Divriği', 'Doğanşar', 'Gemerek', 'Gölova', 'Gürün', 'Hafik', 'İmranlı', 'Kangal', 'Koyulhisar', 'Merkez', 'Şarkışla', 'Suşehri', 'Ulaş', 'Yıldızeli', 'Zara']),
  (59, array['Çerkezköy', 'Çorlu', 'Ergene', 'Hayrabolu', 'Kapaklı', 'Malkara', 'Marmaraereğlisi', 'Muratlı', 'Saray', 'Şarköy', 'Süleymanpaşa']),
  (60, array['Almus', 'Artova', 'Başçiftlik', 'Erbaa', 'Merkez', 'Niksar', 'Pazar', 'Reşadiye', 'Sulusaray', 'Turhal', 'Yeşilyurt', 'Zile']),
  (61, array['Akçaabat', 'Araklı', 'Arsin', 'Beşikdüzü', 'Çarşıbaşı', 'Çaykara', 'Dernekpazarı', 'Düzköy', 'Hayrat', 'Köprübaşı', 'Maçka', 'Of', 'Ortahisar', 'Şalpazarı', 'Sürmene', 'Tonya', 'Vakfıkebir', 'Yomra']),
  (62, array['Çemişgezek', 'Hozat', 'Mazgirt', 'Merkez', 'Nazımiye', 'Ovacık', 'Pertek', 'Pülümür']),
  (63, array['Akçakale', 'Birecik', 'Bozova', 'Ceylanpınar', 'Eyyübiye', 'Halfeti', 'Haliliye', 'Harran', 'Hilvan', 'Karaköprü', 'Siverek', 'Suruç', 'Viranşehir']),
  (64, array['Banaz', 'Eşme', 'Karahallı', 'Merkez', 'Sivaslı', 'Ulubey']),
  (65, array['Bahçesaray', 'Başkale', 'Çaldıran', 'Çatak', 'Edremit', 'Erciş', 'Gevaş', 'Gürpınar', 'İpekyolu', 'Muradiye', 'Özalp', 'Saray', 'Tuşba']),
  (66, array['Akdağmadeni', 'Aydıncık', 'Boğazlıyan', 'Çandır', 'Çayıralan', 'Çekerek', 'Kadışehri', 'Merkez', 'Saraykent', 'Sarıkaya', 'Şefaatli', 'Sorgun', 'Yenifakılı', 'Yerköy']),
  (67, array['Alaplı', 'Çaycuma', 'Devrek', 'Ereğli', 'Gökçebey', 'Kilimli', 'Kozlu', 'Merkez']),
  (68, array['Ağaçören', 'Eskil', 'Gülağaç', 'Güzelyurt', 'Merkez', 'Ortaköy', 'Sarıyahşi', 'Sultanhanı']),
  (69, array['Aydıntepe', 'Demirözü', 'Merkez']),
  (70, array['Ayrancı', 'Başyayla', 'Ermenek', 'Kazımkarabekir', 'Merkez', 'Sarıveliler']),
  (71, array['Bahşili', 'Balışeyh', 'Çelebi', 'Delice', 'Karakeçili', 'Keskin', 'Merkez', 'Sulakyurt', 'Yahşihan']),
  (72, array['Beşiri', 'Gercüş', 'Hasankeyf', 'Kozluk', 'Merkez', 'Sason']),
  (73, array['Beytüşşebap', 'Cizre', 'Güçlükonak', 'İdil', 'Merkez', 'Silopi', 'Uludere']),
  (74, array['Amasra', 'Kurucaşile', 'Merkez', 'Ulus']),
  (75, array['Çıldır', 'Damal', 'Göle', 'Hanak', 'Merkez', 'Posof']),
  (76, array['Aralık', 'Karakoyunlu', 'Merkez', 'Tuzluca']),
  (77, array['Altınova', 'Armutlu', 'Çiftlikköy', 'Çınarcık', 'Merkez', 'Termal']),
  (78, array['Eflani', 'Eskipazar', 'Merkez', 'Ovacık', 'Safranbolu', 'Yenice']),
  (79, array['Elbeyli', 'Merkez', 'Musabeyli', 'Polateli']),
  (80, array['Bahçe', 'Düziçi', 'Hasanbeyli', 'Kadirli', 'Merkez', 'Sumbas', 'Toprakkale']),
  (81, array['Akçakoca', 'Çilimli', 'Cumayeri', 'Gölyaka', 'Gümüşova', 'Kaynaşlı', 'Merkez', 'Yığılca'])
) as d(city_id, names)
join core.cities c on c.id = d.city_id;

insert into core.brands (name) values
  ('Alfa Romeo'),
  ('Aprilia'),
  ('Arctic Cat'),
  ('Audi'),
  ('Benelli'),
  ('BMC'),
  ('BMW'),
  ('BYD'),
  ('Can-Am'),
  ('CF Moto'),
  ('Chevrolet'),
  ('Chrysler'),
  ('Citroen'),
  ('Cupra'),
  ('Dacia'),
  ('Daewoo'),
  ('DAF'),
  ('Daihatsu'),
  ('Dodge'),
  ('DS Automobiles'),
  ('Ducati'),
  ('Fiat'),
  ('Ford'),
  ('Ford Trucks'),
  ('Fuso'),
  ('Harley-Davidson'),
  ('Honda'),
  ('Husqvarna'),
  ('Hyundai'),
  ('Indian'),
  ('Infiniti'),
  ('Isuzu'),
  ('Iveco'),
  ('Jaguar'),
  ('Jeep'),
  ('Kawasaki'),
  ('Kia'),
  ('KTM'),
  ('Kymco'),
  ('Lada'),
  ('Land Rover'),
  ('Lexus'),
  ('Mahindra'),
  ('MAN'),
  ('Maserati'),
  ('Mazda'),
  ('Mercedes-Benz'),
  ('MG'),
  ('Mini'),
  ('Mitsubishi'),
  ('Mondial'),
  ('Moto Guzzi'),
  ('MV Agusta'),
  ('Nissan'),
  ('Opel'),
  ('Otokar'),
  ('Peugeot'),
  ('Piaggio'),
  ('Polaris'),
  ('Porsche'),
  ('Renault'),
  ('Renault Trucks'),
  ('RKS'),
  ('Rover'),
  ('Royal Enfield'),
  ('Scania'),
  ('Seat'),
  ('Skoda'),
  ('Smart'),
  ('SsangYong'),
  ('Subaru'),
  ('Suzuki'),
  ('SYM'),
  ('Tesla'),
  ('Tofaş'),
  ('Togg'),
  ('Toyota'),
  ('Triumph'),
  ('Vespa'),
  ('Volkswagen'),
  ('Volvo'),
  ('Yamaha');

insert into core.brand_vehicle_types (brand_id, vehicle_type)
select b.id, v.vt
from (values
  ('Alfa Romeo', 'otomobil'),
  ('Alfa Romeo', 'suv_pickup'),
  ('Audi', 'otomobil'),
  ('Audi', 'suv_pickup'),
  ('Audi', 'elektrikli'),
  ('BMW', 'otomobil'),
  ('BMW', 'suv_pickup'),
  ('BMW', 'elektrikli'),
  ('BMW', 'motorsiklet_utv_atv'),
  ('Chevrolet', 'otomobil'),
  ('Chevrolet', 'suv_pickup'),
  ('Chrysler', 'otomobil'),
  ('Citroen', 'otomobil'),
  ('Citroen', 'suv_pickup'),
  ('Citroen', 'minivan_panelvan'),
  ('Citroen', 'elektrikli'),
  ('Cupra', 'otomobil'),
  ('Cupra', 'suv_pickup'),
  ('Cupra', 'elektrikli'),
  ('Dacia', 'otomobil'),
  ('Dacia', 'suv_pickup'),
  ('Dacia', 'minivan_panelvan'),
  ('Dacia', 'elektrikli'),
  ('Daewoo', 'otomobil'),
  ('Daihatsu', 'otomobil'),
  ('Daihatsu', 'suv_pickup'),
  ('DS Automobiles', 'otomobil'),
  ('DS Automobiles', 'suv_pickup'),
  ('Fiat', 'otomobil'),
  ('Fiat', 'suv_pickup'),
  ('Fiat', 'minivan_panelvan'),
  ('Fiat', 'elektrikli'),
  ('Ford', 'otomobil'),
  ('Ford', 'suv_pickup'),
  ('Ford', 'minivan_panelvan'),
  ('Ford', 'elektrikli'),
  ('Ford Trucks', 'ticari'),
  ('Honda', 'otomobil'),
  ('Honda', 'suv_pickup'),
  ('Honda', 'elektrikli'),
  ('Honda', 'motorsiklet_utv_atv'),
  ('Hyundai', 'otomobil'),
  ('Hyundai', 'suv_pickup'),
  ('Hyundai', 'minivan_panelvan'),
  ('Hyundai', 'elektrikli'),
  ('Infiniti', 'otomobil'),
  ('Infiniti', 'suv_pickup'),
  ('Jaguar', 'otomobil'),
  ('Jaguar', 'suv_pickup'),
  ('Jaguar', 'elektrikli'),
  ('Kia', 'otomobil'),
  ('Kia', 'suv_pickup'),
  ('Kia', 'minivan_panelvan'),
  ('Kia', 'elektrikli'),
  ('Lada', 'otomobil'),
  ('Lada', 'suv_pickup'),
  ('Lexus', 'otomobil'),
  ('Lexus', 'suv_pickup'),
  ('Maserati', 'otomobil'),
  ('Maserati', 'suv_pickup'),
  ('Mazda', 'otomobil'),
  ('Mazda', 'suv_pickup'),
  ('Mazda', 'elektrikli'),
  ('Mercedes-Benz', 'otomobil'),
  ('Mercedes-Benz', 'suv_pickup'),
  ('Mercedes-Benz', 'minivan_panelvan'),
  ('Mercedes-Benz', 'elektrikli'),
  ('Mercedes-Benz', 'ticari'),
  ('MG', 'otomobil'),
  ('MG', 'suv_pickup'),
  ('MG', 'elektrikli'),
  ('Mini', 'otomobil'),
  ('Mini', 'suv_pickup'),
  ('Mini', 'elektrikli'),
  ('Mitsubishi', 'otomobil'),
  ('Mitsubishi', 'suv_pickup'),
  ('Nissan', 'otomobil'),
  ('Nissan', 'suv_pickup'),
  ('Nissan', 'minivan_panelvan'),
  ('Nissan', 'elektrikli'),
  ('Opel', 'otomobil'),
  ('Opel', 'suv_pickup'),
  ('Opel', 'minivan_panelvan'),
  ('Opel', 'elektrikli'),
  ('Peugeot', 'otomobil'),
  ('Peugeot', 'suv_pickup'),
  ('Peugeot', 'minivan_panelvan'),
  ('Peugeot', 'elektrikli'),
  ('Peugeot', 'motorsiklet_utv_atv'),
  ('Porsche', 'otomobil'),
  ('Porsche', 'suv_pickup'),
  ('Porsche', 'elektrikli'),
  ('Renault', 'otomobil'),
  ('Renault', 'suv_pickup'),
  ('Renault', 'minivan_panelvan'),
  ('Renault', 'elektrikli'),
  ('Renault Trucks', 'ticari'),
  ('Rover', 'otomobil'),
  ('Seat', 'otomobil'),
  ('Seat', 'suv_pickup'),
  ('Skoda', 'otomobil'),
  ('Skoda', 'suv_pickup'),
  ('Skoda', 'elektrikli'),
  ('Smart', 'otomobil'),
  ('Smart', 'elektrikli'),
  ('Subaru', 'otomobil'),
  ('Subaru', 'suv_pickup'),
  ('Suzuki', 'otomobil'),
  ('Suzuki', 'suv_pickup'),
  ('Suzuki', 'motorsiklet_utv_atv'),
  ('Tesla', 'elektrikli'),
  ('Tofaş', 'otomobil'),
  ('Togg', 'elektrikli'),
  ('Toyota', 'otomobil'),
  ('Toyota', 'suv_pickup'),
  ('Toyota', 'minivan_panelvan'),
  ('Toyota', 'elektrikli'),
  ('Volkswagen', 'otomobil'),
  ('Volkswagen', 'suv_pickup'),
  ('Volkswagen', 'minivan_panelvan'),
  ('Volkswagen', 'elektrikli'),
  ('Volkswagen', 'ticari'),
  ('Volvo', 'otomobil'),
  ('Volvo', 'suv_pickup'),
  ('Volvo', 'elektrikli'),
  ('Volvo', 'ticari'),
  ('BYD', 'elektrikli'),
  ('Jeep', 'suv_pickup'),
  ('Land Rover', 'suv_pickup'),
  ('Dodge', 'otomobil'),
  ('Dodge', 'suv_pickup'),
  ('Isuzu', 'suv_pickup'),
  ('Isuzu', 'ticari'),
  ('SsangYong', 'suv_pickup'),
  ('Mahindra', 'suv_pickup'),
  ('BMC', 'ticari'),
  ('DAF', 'ticari'),
  ('Fuso', 'ticari'),
  ('Iveco', 'ticari'),
  ('Iveco', 'minivan_panelvan'),
  ('MAN', 'ticari'),
  ('Otokar', 'ticari'),
  ('Scania', 'ticari'),
  ('Aprilia', 'motorsiklet_utv_atv'),
  ('Arctic Cat', 'motorsiklet_utv_atv'),
  ('Benelli', 'motorsiklet_utv_atv'),
  ('Can-Am', 'motorsiklet_utv_atv'),
  ('Ducati', 'motorsiklet_utv_atv'),
  ('Harley-Davidson', 'motorsiklet_utv_atv'),
  ('Husqvarna', 'motorsiklet_utv_atv'),
  ('Indian', 'motorsiklet_utv_atv'),
  ('Kawasaki', 'motorsiklet_utv_atv'),
  ('KTM', 'motorsiklet_utv_atv'),
  ('Kymco', 'motorsiklet_utv_atv'),
  ('Moto Guzzi', 'motorsiklet_utv_atv'),
  ('MV Agusta', 'motorsiklet_utv_atv'),
  ('Piaggio', 'motorsiklet_utv_atv'),
  ('Polaris', 'motorsiklet_utv_atv'),
  ('Royal Enfield', 'motorsiklet_utv_atv'),
  ('SYM', 'motorsiklet_utv_atv'),
  ('Triumph', 'motorsiklet_utv_atv'),
  ('Vespa', 'motorsiklet_utv_atv'),
  ('Yamaha', 'motorsiklet_utv_atv'),
  ('Mondial', 'motorsiklet_utv_atv'),
  ('RKS', 'motorsiklet_utv_atv'),
  ('CF Moto', 'motorsiklet_utv_atv')
) as v(brand, vt)
join core.brands b on b.name = v.brand;

insert into core.models (brand_id, vehicle_type, name)
select b.id, v.vt, unnest(v.names)
from (values
  ('Alfa Romeo', 'otomobil', array['Giulietta', 'Giulia', 'MiTo', '147', '156', '159']),
  ('Alfa Romeo', 'suv_pickup', array['Stelvio', 'Tonale']),
  ('Audi', 'otomobil', array['A1', 'A3', 'A4', 'A5', 'A6', 'A7', 'A8', 'TT', 'S3', 'S4', 'RS3', 'RS6']),
  ('Audi', 'suv_pickup', array['Q2', 'Q3', 'Q5', 'Q7', 'Q8']),
  ('Audi', 'elektrikli', array['e-tron', 'Q4 e-tron', 'e-tron GT', 'Q8 e-tron']),
  ('BMW', 'otomobil', array['1 Serisi', '2 Serisi', '3 Serisi', '4 Serisi', '5 Serisi', '6 Serisi', '7 Serisi', '8 Serisi', 'Z4', 'M3', 'M4', 'M5']),
  ('BMW', 'suv_pickup', array['X1', 'X2', 'X3', 'X4', 'X5', 'X6', 'X7']),
  ('BMW', 'elektrikli', array['i3', 'i4', 'i5', 'i7', 'iX', 'iX1', 'iX3']),
  ('Chevrolet', 'otomobil', array['Aveo', 'Cruze', 'Spark', 'Lacetti', 'Kalos', 'Camaro']),
  ('Chevrolet', 'suv_pickup', array['Captiva', 'Trax']),
  ('Chrysler', 'otomobil', array['300C', 'PT Cruiser', 'Sebring']),
  ('Citroen', 'otomobil', array['C1', 'C3', 'C4', 'C5', 'C-Elysée', 'DS3', 'Saxo', 'Xsara']),
  ('Citroen', 'suv_pickup', array['C3 Aircross', 'C4 Cactus', 'C5 Aircross']),
  ('Citroen', 'minivan_panelvan', array['Berlingo', 'Jumpy', 'Jumper', 'Nemo']),
  ('Citroen', 'elektrikli', array['ë-C4', 'ë-C3']),
  ('Cupra', 'otomobil', array['Leon']),
  ('Cupra', 'suv_pickup', array['Formentor', 'Ateca', 'Terramar']),
  ('Cupra', 'elektrikli', array['Born']),
  ('Dacia', 'otomobil', array['Sandero', 'Logan']),
  ('Dacia', 'suv_pickup', array['Duster', 'Bigster']),
  ('Dacia', 'minivan_panelvan', array['Dokker', 'Lodgy', 'Jogger']),
  ('Dacia', 'elektrikli', array['Spring']),
  ('Daewoo', 'otomobil', array['Lanos', 'Matiz', 'Nubira', 'Tico', 'Leganza', 'Kalos']),
  ('Daihatsu', 'otomobil', array['Sirion', 'Cuore', 'Materia']),
  ('Daihatsu', 'suv_pickup', array['Terios']),
  ('DS Automobiles', 'otomobil', array['DS 3', 'DS 4', 'DS 5', 'DS 9']),
  ('DS Automobiles', 'suv_pickup', array['DS 7']),
  ('Fiat', 'otomobil', array['Egea', 'Linea', 'Punto', 'Grande Punto', 'Albea', 'Palio', 'Tipo', '500', 'Bravo', 'Brava', 'Marea', 'Panda', 'Siena', 'Uno', 'Tempra']),
  ('Fiat', 'suv_pickup', array['500X', 'Fullback', 'Freemont']),
  ('Fiat', 'minivan_panelvan', array['Doblo', 'Fiorino', 'Ducato', 'Scudo', 'Talento', 'Qubo']),
  ('Fiat', 'elektrikli', array['500e', 'Grande Panda']),
  ('Ford', 'otomobil', array['Fiesta', 'Focus', 'Mondeo', 'Fusion', 'Ka', 'Mustang', 'Escort', 'Taunus']),
  ('Ford', 'suv_pickup', array['Kuga', 'Puma', 'EcoSport', 'Edge', 'Ranger', 'Explorer']),
  ('Ford', 'minivan_panelvan', array['Tourneo Courier', 'Tourneo Connect', 'Tourneo Custom', 'Transit Connect', 'Transit Courier', 'Transit Custom', 'Transit', 'Courier', 'Galaxy', 'S-Max', 'C-Max', 'B-Max']),
  ('Ford', 'elektrikli', array['Mustang Mach-E', 'Puma Gen-E', 'E-Transit']),
  ('Ford Trucks', 'ticari', array['F-MAX', 'Cargo', 'F-Line', 'Çekici']),
  ('Honda', 'otomobil', array['Civic', 'Accord', 'City', 'Jazz', 'CR-Z', 'Legend', 'Insight']),
  ('Honda', 'suv_pickup', array['CR-V', 'HR-V', 'ZR-V']),
  ('Honda', 'elektrikli', array['e', 'e:Ny1']),
  ('Hyundai', 'otomobil', array['i10', 'i20', 'i30', 'i40', 'Accent', 'Accent Blue', 'Elantra', 'Getz', 'Sonata', 'Veloster', 'Excel', 'Atos']),
  ('Hyundai', 'suv_pickup', array['Tucson', 'Kona', 'Bayon', 'Santa Fe', 'Creta', 'ix35', 'ix20']),
  ('Hyundai', 'minivan_panelvan', array['H-1', 'Staria', 'H100', 'H350']),
  ('Hyundai', 'elektrikli', array['Ioniq', 'Ioniq 5', 'Ioniq 6', 'Kona Electric']),
  ('Infiniti', 'otomobil', array['Q30', 'Q50']),
  ('Infiniti', 'suv_pickup', array['QX50', 'QX30']),
  ('Jaguar', 'otomobil', array['XE', 'XF', 'XJ', 'F-Type']),
  ('Jaguar', 'suv_pickup', array['F-Pace', 'E-Pace']),
  ('Jaguar', 'elektrikli', array['I-Pace']),
  ('Kia', 'otomobil', array['Picanto', 'Rio', 'Ceed', 'Cerato', 'Optima', 'Stinger', 'Pro Ceed', 'Pride', 'Magentis']),
  ('Kia', 'suv_pickup', array['Sportage', 'Sorento', 'Stonic', 'Niro', 'XCeed', 'Seltos', 'Soul']),
  ('Kia', 'minivan_panelvan', array['Carnival', 'Carens', 'Venga']),
  ('Kia', 'elektrikli', array['EV6', 'EV9', 'Niro EV', 'Soul EV']),
  ('Lada', 'otomobil', array['Vesta', 'Samara', 'Kalina', 'Granta', 'Toros', 'Priora']),
  ('Lada', 'suv_pickup', array['Niva']),
  ('Lexus', 'otomobil', array['IS', 'ES', 'GS', 'LS', 'CT', 'RC']),
  ('Lexus', 'suv_pickup', array['NX', 'RX', 'UX', 'LX']),
  ('Maserati', 'otomobil', array['Ghibli', 'Quattroporte', 'GranTurismo']),
  ('Maserati', 'suv_pickup', array['Levante', 'Grecale']),
  ('Mazda', 'otomobil', array['Mazda2', 'Mazda3', 'Mazda6', 'MX-5', 'RX-8']),
  ('Mazda', 'suv_pickup', array['CX-3', 'CX-30', 'CX-5', 'CX-60']),
  ('Mazda', 'elektrikli', array['MX-30']),
  ('Mercedes-Benz', 'otomobil', array['A Serisi', 'B Serisi', 'C Serisi', 'CLA', 'CLS', 'E Serisi', 'S Serisi', 'SL', 'SLC', 'AMG GT', 'CLK']),
  ('Mercedes-Benz', 'suv_pickup', array['GLA', 'GLB', 'GLC', 'GLE', 'GLS', 'G Serisi', 'X-Class']),
  ('Mercedes-Benz', 'minivan_panelvan', array['Vito', 'V Serisi', 'Sprinter', 'Citan', 'Viano']),
  ('Mercedes-Benz', 'elektrikli', array['EQA', 'EQB', 'EQC', 'EQE', 'EQS']),
  ('Mercedes-Benz', 'ticari', array['Actros', 'Atego', 'Axor', 'Arocs', 'Tourismo', 'Travego', 'Sprinter Kamyonet']),
  ('MG', 'otomobil', array['MG3', 'MG5', 'MG6']),
  ('MG', 'suv_pickup', array['ZS', 'HS', 'Marvel R']),
  ('MG', 'elektrikli', array['MG4', 'MG5 Electric', 'ZS EV', 'Cyberster']),
  ('Mini', 'otomobil', array['Cooper', 'One', 'Clubman', 'Cabrio', 'John Cooper Works']),
  ('Mini', 'suv_pickup', array['Countryman', 'Paceman']),
  ('Mini', 'elektrikli', array['Cooper SE']),
  ('Mitsubishi', 'otomobil', array['Lancer', 'Colt', 'Space Star', 'Mirage', 'Galant', 'Carisma']),
  ('Mitsubishi', 'suv_pickup', array['ASX', 'Outlander', 'Eclipse Cross', 'L200', 'Pajero']),
  ('Nissan', 'otomobil', array['Micra', 'Note', 'Almera', 'Primera', 'Sunny', 'Tiida', 'Maxima']),
  ('Nissan', 'suv_pickup', array['Qashqai', 'Juke', 'X-Trail', 'Navara', 'Murano', 'Kicks', 'Patrol']),
  ('Nissan', 'minivan_panelvan', array['NV200', 'Primastar', 'Interstar', 'Townstar']),
  ('Nissan', 'elektrikli', array['Leaf', 'Ariya']),
  ('Opel', 'otomobil', array['Corsa', 'Astra', 'Insignia', 'Vectra', 'Tigra', 'Omega', 'Kadett', 'Calibra', 'Agila']),
  ('Opel', 'suv_pickup', array['Mokka', 'Crossland', 'Grandland', 'Frontera']),
  ('Opel', 'minivan_panelvan', array['Combo', 'Vivaro', 'Movano', 'Zafira', 'Meriva']),
  ('Opel', 'elektrikli', array['Corsa-e', 'Mokka-e', 'Astra Electric']),
  ('Peugeot', 'otomobil', array['106', '206', '207', '208', '301', '307', '308', '406', '407', '408', '508', 'RCZ']),
  ('Peugeot', 'suv_pickup', array['2008', '3008', '5008']),
  ('Peugeot', 'minivan_panelvan', array['Partner', 'Rifter', 'Expert', 'Traveller', 'Boxer', 'Bipper']),
  ('Peugeot', 'elektrikli', array['e-208', 'e-2008', 'e-308']),
  ('Porsche', 'otomobil', array['911', '718 Boxster', '718 Cayman', 'Panamera']),
  ('Porsche', 'suv_pickup', array['Macan', 'Cayenne']),
  ('Porsche', 'elektrikli', array['Taycan']),
  ('Renault', 'otomobil', array['Clio', 'Megane', 'Symbol', 'Fluence', 'Laguna', 'Talisman', 'Twingo', 'Taliant', 'Latitude', 'R12', 'R9', 'R19', 'Safrane']),
  ('Renault', 'suv_pickup', array['Captur', 'Kadjar', 'Koleos', 'Austral', 'Arkana']),
  ('Renault', 'minivan_panelvan', array['Kangoo', 'Trafic', 'Master', 'Express', 'Scenic', 'Espace']),
  ('Renault', 'elektrikli', array['Zoe', 'Megane E-Tech', 'Twingo E-Tech', 'Kangoo E-Tech']),
  ('Renault Trucks', 'ticari', array['T', 'T High', 'C', 'K', 'D', 'Premium', 'Midlum', 'Master Kamyonet']),
  ('Rover', 'otomobil', array['25', '45', '75', '214', '416']),
  ('Seat', 'otomobil', array['Ibiza', 'Leon', 'Toledo', 'Cordoba', 'Altea', 'Exeo', 'Arosa']),
  ('Seat', 'suv_pickup', array['Arona', 'Ateca', 'Tarraco']),
  ('Skoda', 'otomobil', array['Fabia', 'Octavia', 'Superb', 'Rapid', 'Roomster', 'Scala', 'Felicia']),
  ('Skoda', 'suv_pickup', array['Kamiq', 'Karoq', 'Kodiaq', 'Yeti']),
  ('Skoda', 'elektrikli', array['Enyaq', 'Elroq']),
  ('Smart', 'otomobil', array['Fortwo', 'Forfour']),
  ('Smart', 'elektrikli', array['#1', '#3']),
  ('Subaru', 'otomobil', array['Impreza', 'Legacy', 'Levorg', 'BRZ']),
  ('Subaru', 'suv_pickup', array['XV', 'Forester', 'Outback', 'Crosstrek']),
  ('Suzuki', 'otomobil', array['Swift', 'Alto', 'SX4', 'Baleno', 'Ignis', 'Celerio', 'Splash']),
  ('Suzuki', 'suv_pickup', array['Vitara', 'S-Cross', 'Jimny', 'Grand Vitara']),
  ('Tesla', 'elektrikli', array['Model S', 'Model 3', 'Model X', 'Model Y']),
  ('Tofaş', 'otomobil', array['Şahin', 'Kartal', 'Doğan', 'Serçe', 'Murat 124', 'Murat 131']),
  ('Togg', 'elektrikli', array['T10X', 'T10F']),
  ('Toyota', 'otomobil', array['Corolla', 'Yaris', 'Auris', 'Avensis', 'Camry', 'Prius', 'GT86', 'Aygo', 'Carina', 'Celica', 'Supra']),
  ('Toyota', 'suv_pickup', array['C-HR', 'RAV4', 'Land Cruiser', 'Hilux', 'Yaris Cross', 'Highlander', 'Fortuner']),
  ('Toyota', 'minivan_panelvan', array['Proace', 'Proace City', 'Verso', 'Hiace']),
  ('Toyota', 'elektrikli', array['bZ4X', 'bZ3X']),
  ('Volkswagen', 'otomobil', array['Polo', 'Golf', 'Passat', 'Jetta', 'Arteon', 'Scirocco', 'Bora', 'Beetle', 'Lupo', 'CC', 'Vento', 'Santana']),
  ('Volkswagen', 'suv_pickup', array['T-Cross', 'T-Roc', 'Tiguan', 'Touareg', 'Taigo', 'Amarok']),
  ('Volkswagen', 'minivan_panelvan', array['Caddy', 'Transporter', 'Caravelle', 'Multivan', 'Crafter', 'Touran', 'Sharan']),
  ('Volkswagen', 'elektrikli', array['ID.3', 'ID.4', 'ID.5', 'ID.7', 'ID. Buzz', 'e-Golf', 'e-up!']),
  ('Volkswagen', 'ticari', array['Constellation', 'Delivery']),
  ('Volvo', 'otomobil', array['S40', 'S60', 'S80', 'S90', 'V40', 'V50', 'V60', 'V90']),
  ('Volvo', 'suv_pickup', array['XC40', 'XC60', 'XC90']),
  ('Volvo', 'elektrikli', array['EX30', 'C40', 'EX90', 'EC40']),
  ('Volvo', 'ticari', array['FH', 'FM', 'FMX', 'FL', 'FE']),
  ('BYD', 'elektrikli', array['Atto 3', 'Seal', 'Dolphin', 'Han', 'Tang', 'Sealion 7']),
  ('Jeep', 'suv_pickup', array['Renegade', 'Compass', 'Cherokee', 'Grand Cherokee', 'Wrangler', 'Avenger', 'Gladiator']),
  ('Land Rover', 'suv_pickup', array['Defender', 'Discovery', 'Discovery Sport', 'Freelander', 'Range Rover', 'Range Rover Sport', 'Range Rover Evoque', 'Range Rover Velar']),
  ('Dodge', 'otomobil', array['Challenger', 'Charger', 'Avenger', 'Caliber']),
  ('Dodge', 'suv_pickup', array['Durango', 'Nitro', 'Ram']),
  ('Isuzu', 'suv_pickup', array['D-Max']),
  ('Isuzu', 'ticari', array['NPR', 'NQR', 'NMR']),
  ('SsangYong', 'suv_pickup', array['Korando', 'Rexton', 'Tivoli', 'Musso', 'Torres']),
  ('BMC', 'ticari', array['Fatih', 'Levend', 'Probus', 'Profesyonel', 'Pro 935', 'Tugra']),
  ('DAF', 'ticari', array['XF', 'XG', 'CF', 'LF', 'XD']),
  ('Fuso', 'ticari', array['Canter']),
  ('Iveco', 'ticari', array['Daily', 'Eurocargo', 'Stralis', 'S-Way', 'Trakker']),
  ('Iveco', 'minivan_panelvan', array['Daily Minibüs']),
  ('MAN', 'ticari', array['TGX', 'TGS', 'TGL', 'TGM', 'TGE']),
  ('Otokar', 'ticari', array['Sultan', 'Atlas', 'Kent', 'Doruk', 'Navigo', 'Vectio']),
  ('Scania', 'ticari', array['R Serisi', 'S Serisi', 'P Serisi', 'G Serisi', 'L Serisi'])
) as v(brand, vt, names)
join core.brands b on b.name = v.brand;

insert into core.catalog_options (group_key, code, label, sort_order) values
  ('fuel', 'benzin', 'Benzin', 1),
  ('fuel', 'dizel', 'Dizel', 2),
  ('fuel', 'lpg', 'LPG (Benzin ve LPG)', 3),
  ('fuel', 'hibrit', 'Hibrit', 4),
  ('fuel', 'plugin_hibrit', 'Plug-in Hibrit', 5),
  ('fuel', 'elektrik', 'Elektrik', 6),
  ('gear', 'manuel', 'Manuel', 1),
  ('gear', 'otomatik', 'Otomatik', 2),
  ('gear', 'yari_otomatik', 'Yarı Otomatik', 3),
  ('body', 'sedan', 'Sedan', 1),
  ('body', 'hatchback', 'Hatchback', 2),
  ('body', 'station_wagon', 'Station Wagon', 3),
  ('body', 'coupe', 'Coupe', 4),
  ('body', 'cabrio', 'Cabrio', 5),
  ('body', 'suv', 'SUV', 6),
  ('body', 'mpv', 'MPV ve Minivan', 7),
  ('body', 'pickup', 'Pickup', 8),
  ('body', 'panelvan', 'Panelvan', 9),
  ('body', 'kamyonet', 'Kamyonet', 10),
  ('body', 'kamyon', 'Kamyon', 11),
  ('body', 'cekici', 'Çekici', 12),
  ('body', 'otobus', 'Otobüs ve Minibüs', 13),
  ('body', 'motosiklet', 'Motosiklet', 14),
  ('body', 'atv_utv', 'ATV ve UTV', 15),
  ('drive', 'onden', 'Önden çekiş', 1),
  ('drive', 'arkadan', 'Arkadan itiş', 2),
  ('drive', 'dortceker', '4x4 (Dört çeker)', 3),
  ('color', 'beyaz', 'Beyaz', 1),
  ('color', 'siyah', 'Siyah', 2),
  ('color', 'gri', 'Gri', 3),
  ('color', 'gumus', 'Gümüş Gri', 4),
  ('color', 'fume', 'Füme', 5),
  ('color', 'mavi', 'Mavi', 6),
  ('color', 'lacivert', 'Lacivert', 7),
  ('color', 'kirmizi', 'Kırmızı', 8),
  ('color', 'bordo', 'Bordo', 9),
  ('color', 'yesil', 'Yeşil', 10),
  ('color', 'sari', 'Sarı', 11),
  ('color', 'turuncu', 'Turuncu', 12),
  ('color', 'kahverengi', 'Kahverengi', 13),
  ('color', 'bej', 'Bej', 14),
  ('color', 'mor', 'Mor', 15),
  ('color', 'pembe', 'Pembe', 16),
  ('color', 'altin', 'Altın', 17),
  ('color', 'turkuaz', 'Turkuaz', 18),
  ('color', 'diger', 'Diğer', 19),
  ('engine_car', '0.9', '0.9 L', 1),
  ('engine_car', '1.0', '1.0 L', 2),
  ('engine_car', '1.1', '1.1 L', 3),
  ('engine_car', '1.2', '1.2 L', 4),
  ('engine_car', '1.3', '1.3 L', 5),
  ('engine_car', '1.4', '1.4 L', 6),
  ('engine_car', '1.5', '1.5 L', 7),
  ('engine_car', '1.6', '1.6 L', 8),
  ('engine_car', '1.8', '1.8 L', 9),
  ('engine_car', '1.9', '1.9 L', 10),
  ('engine_car', '2.0', '2.0 L', 11),
  ('engine_car', '2.2', '2.2 L', 12),
  ('engine_car', '2.3', '2.3 L', 13),
  ('engine_car', '2.4', '2.4 L', 14),
  ('engine_car', '2.5', '2.5 L', 15),
  ('engine_car', '2.7', '2.7 L', 16),
  ('engine_car', '2.8', '2.8 L', 17),
  ('engine_car', '3.0', '3.0 L', 18),
  ('engine_car', '3.2', '3.2 L', 19),
  ('engine_car', '3.5', '3.5 L', 20),
  ('engine_car', '3.6', '3.6 L', 21),
  ('engine_car', '3.8', '3.8 L', 22),
  ('engine_car', '4.0', '4.0 L', 23),
  ('engine_car', '4.4', '4.4 L', 24),
  ('engine_car', '4.6', '4.6 L', 25),
  ('engine_car', '5.0', '5.0 L', 26),
  ('engine_car', '5.5', '5.5 L', 27),
  ('engine_car', '6.0', '6.0 L', 28),
  ('engine_moto', '50cc', '50 cc', 1),
  ('engine_moto', '125cc', '125 cc', 2),
  ('engine_moto', '150cc', '150 cc', 3),
  ('engine_moto', '200cc', '200 cc', 4),
  ('engine_moto', '250cc', '250 cc', 5),
  ('engine_moto', '300cc', '300 cc', 6),
  ('engine_moto', '400cc', '400 cc', 7),
  ('engine_moto', '500cc', '500 cc', 8),
  ('engine_moto', '600cc', '600 cc', 9),
  ('engine_moto', '650cc', '650 cc', 10),
  ('engine_moto', '700cc', '700 cc', 11),
  ('engine_moto', '750cc', '750 cc', 12),
  ('engine_moto', '800cc', '800 cc', 13),
  ('engine_moto', '900cc', '900 cc', 14),
  ('engine_moto', '1000cc', '1000 cc', 15),
  ('engine_moto', '1100cc', '1100 cc', 16),
  ('engine_moto', '1200cc', '1200 cc', 17),
  ('engine_moto', '1300cc', '1300 cc', 18),
  ('engine_moto', '1400cc', '1400 cc', 19),
  ('engine_moto', '1500cc', '1500 cc', 20),
  ('engine_moto', '1600cc', '1600 cc', 21),
  ('engine_moto', '1800cc', '1800 cc', 22);

-- ---------- Erişim kuralları ----------
alter table core.cities               enable row level security;
alter table core.districts            enable row level security;
alter table core.city_service_flags   enable row level security;
alter table core.vehicle_types        enable row level security;
alter table core.brands               enable row level security;
alter table core.brand_vehicle_types  enable row level security;
alter table core.models               enable row level security;
alter table core.sub_models           enable row level security;
alter table core.catalog_options      enable row level security;

-- Herkes okuyabilir
create policy cities_read       on core.cities              for select to anon, authenticated using (true);
create policy districts_read    on core.districts           for select to anon, authenticated using (true);
create policy city_flags_read   on core.city_service_flags  for select to anon, authenticated using (true);
create policy vtypes_read       on core.vehicle_types       for select to anon, authenticated using (true);
create policy brands_read       on core.brands              for select to anon, authenticated using (true);
create policy brand_vt_read     on core.brand_vehicle_types for select to anon, authenticated using (true);
create policy models_read       on core.models              for select to anon, authenticated using (true);
create policy sub_models_read   on core.sub_models          for select to anon, authenticated using (true);
create policy options_read      on core.catalog_options     for select to anon, authenticated using (true);

-- Yalnızca ayarlar alanında düzenleme yetkisi olan (iki adımlı doğrulamalı) yönetici yazabilir
create policy cities_write      on core.cities              for all to authenticated
  using (core.has_permission('settings', 'edit')) with check (core.has_permission('settings', 'edit'));
create policy districts_write   on core.districts           for all to authenticated
  using (core.has_permission('settings', 'edit')) with check (core.has_permission('settings', 'edit'));
create policy brands_write      on core.brands              for all to authenticated
  using (core.has_permission('settings', 'edit')) with check (core.has_permission('settings', 'edit'));
create policy brand_vt_write    on core.brand_vehicle_types for all to authenticated
  using (core.has_permission('settings', 'edit')) with check (core.has_permission('settings', 'edit'));
create policy models_write      on core.models              for all to authenticated
  using (core.has_permission('settings', 'edit')) with check (core.has_permission('settings', 'edit'));
create policy sub_models_write  on core.sub_models          for all to authenticated
  using (core.has_permission('settings', 'edit')) with check (core.has_permission('settings', 'edit'));
create policy options_write     on core.catalog_options     for all to authenticated
  using (core.has_permission('settings', 'edit')) with check (core.has_permission('settings', 'edit'));

grant select on core.cities, core.districts, core.city_service_flags, core.vehicle_types, core.brands,
                core.brand_vehicle_types, core.models, core.sub_models, core.catalog_options
  to anon, authenticated;
grant insert, update, delete on core.cities, core.districts, core.brands, core.brand_vehicle_types,
                core.models, core.sub_models, core.catalog_options to authenticated;
grant usage on all sequences in schema core to authenticated;

-- Katalogdaki her değişiklik denetim kaydına yazılır (başlangıç verisi girildikten sonra)
create or replace function core.audit_row_change() returns trigger
language plpgsql security definer set search_path = core, pg_temp as $$
declare r jsonb;
begin
  r := to_jsonb(case when tg_op = 'DELETE' then old else new end);
  insert into core.audit_log (actor_id, action, entity, entity_id, old_value, new_value)
  values (auth.uid(), lower(tg_op), tg_table_name, coalesce(r ->> 'id', r ->> 'code'),
          case when tg_op <> 'INSERT' then to_jsonb(old) end,
          case when tg_op <> 'DELETE' then to_jsonb(new) end);
  return null;
end $$;

create trigger audit_cities     after insert or update or delete on core.cities              for each row execute function core.audit_row_change();
create trigger audit_districts  after insert or update or delete on core.districts           for each row execute function core.audit_row_change();
create trigger audit_brands     after insert or update or delete on core.brands              for each row execute function core.audit_row_change();
create trigger audit_brand_vt   after insert or update or delete on core.brand_vehicle_types for each row execute function core.audit_row_change();
create trigger audit_models     after insert or update or delete on core.models              for each row execute function core.audit_row_change();
create trigger audit_sub_models after insert or update or delete on core.sub_models          for each row execute function core.audit_row_change();
create trigger audit_options    after insert or update or delete on core.catalog_options     for each row execute function core.audit_row_change();

-- İl bazlı ekspertiz anahtarı: kapalı başlar, yetkili yönetici açar
create or replace function core.set_city_service(p_city smallint, p_service text, p_enabled boolean) returns void
language plpgsql security definer set search_path = core, pg_temp as $$
declare v_old boolean;
begin
  if not core.has_permission('expertise', 'edit') then
    raise exception 'Bu hizmeti açıp kapatma yetkin yok' using errcode = 'insufficient_privilege';
  end if;
  select enabled into v_old from core.city_service_flags where city_id = p_city and service = p_service for update;
  if not found then
    raise exception 'İl ya da hizmet bulunamadı' using errcode = 'no_data_found';
  end if;
  update core.city_service_flags set enabled = p_enabled, updated_at = now(), updated_by = auth.uid()
    where city_id = p_city and service = p_service;
  perform core.write_audit('city_service.toggle', 'city_service_flags', p_city::text || ':' || p_service,
                           to_jsonb(v_old), to_jsonb(p_enabled));
end $$;

-- Sunucu içi: bir il için hizmet açık mı
create or replace function core.city_service_enabled(p_city smallint, p_service text) returns boolean
language sql stable security definer set search_path = core, pg_temp as $$
  select coalesce((select enabled from core.city_service_flags where city_id = p_city and service = p_service), false)
$$;

-- Araç sınıfı bazında açık artırma ve ücretsiz ilan izni (admin ayarı)
create or replace function core.set_vehicle_type_flags(p_code text, p_allow_auction boolean, p_allow_free boolean) returns void
language plpgsql security definer set search_path = core, pg_temp as $$
declare v_old core.vehicle_types;
begin
  if not core.has_permission('auction', 'edit') then
    raise exception 'Araç sınıfı ayarını değiştirme yetkin yok' using errcode = 'insufficient_privilege';
  end if;
  select * into v_old from core.vehicle_types where code = p_code for update;
  if not found then
    raise exception 'Araç sınıfı bulunamadı: %', p_code using errcode = 'no_data_found';
  end if;
  update core.vehicle_types set allow_auction = p_allow_auction, allow_free = p_allow_free where code = p_code;
  perform core.write_audit('vehicle_type.flags', 'vehicle_types', p_code,
    jsonb_build_object('allow_auction', v_old.allow_auction, 'allow_free', v_old.allow_free),
    jsonb_build_object('allow_auction', p_allow_auction, 'allow_free', p_allow_free));
end $$;

-- Sunucu içi: ilan verilirken kullanılır. p_kind: 'auction' ya da 'free'
create or replace function core.vehicle_type_allowed(p_code text, p_kind text) returns boolean
language sql stable security definer set search_path = core, pg_temp as $$
  select coalesce((select case p_kind when 'auction' then allow_auction when 'free' then allow_free else false end
                   from core.vehicle_types where code = p_code), false)
$$;

grant execute on function core.set_vehicle_type_flags(text, boolean, boolean) to authenticated;
grant execute on function core.vehicle_type_allowed(text, text) to anon, authenticated;
grant execute on function core.set_city_service(smallint, text, boolean) to authenticated;
grant execute on function core.city_service_enabled(smallint, text) to anon, authenticated;
