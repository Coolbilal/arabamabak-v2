-- 0022: 0021'deki tetikleyici işlevine sabit arama yolu (güvenlik denetimi uyarısı: function_search_path_mutable)
alter function expertise.block_valet_on_self() set search_path = pg_temp;
