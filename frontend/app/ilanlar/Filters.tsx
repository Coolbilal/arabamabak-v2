"use client";
import { useEffect, useRef, useState } from "react";
import Link from "next/link";
import { createBrowserSupabase } from "@/lib/supabase/client";

type IdName = { id: number; name: string };
type TypeOpt = { code: string; label: string };

export type FilterValues = {
  tur: string; sinif: string; il: string; marka: string; model: string;
  yil_min: string; yil_max: string; km_max: string; fiyat_min: string; fiyat_max: string; sirala: string;
};

type Props = { values: FilterValues; cities: IdName[]; types: TypeOpt[]; brands: IdName[]; models: IdName[] };

// Süzme formu. Düz GET formudur (adres çubuğunda paylaşılabilir). Marka seçilince modeller tarayıcıdan gelir.
export default function Filters({ values, cities, types, brands: brands0, models: models0 }: Props) {
  const [vt, setVt] = useState(values.sinif);
  const [brand, setBrand] = useState(values.marka);
  const [model, setModel] = useState(values.model);
  const [brands, setBrands] = useState(brands0);
  const [models, setModels] = useState(models0);
  const first = useRef(true);

  useEffect(() => {
    if (first.current) return;
    let live = true;
    const sb = createBrowserSupabase();
    sb.rpc("list_brands", { p_vehicle_type: vt || null }).then(({ data }) => {
      if (!live) return;
      const list = (data ?? []) as IdName[];
      setBrands(list);
      if (!list.some((b) => String(b.id) === brand)) { setBrand(""); setModel(""); setModels([]); }
    });
    return () => { live = false; };
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [vt]);

  useEffect(() => {
    if (first.current) { first.current = false; return; }
    if (!brand) { setModels([]); setModel(""); return; }
    let live = true;
    createBrowserSupabase()
      .rpc("list_models", { p_brand: Number(brand), p_vehicle_type: vt || null })
      .then(({ data }) => {
        if (!live) return;
        const list = (data ?? []) as IdName[];
        setModels(list);
        if (!list.some((m) => String(m.id) === model)) setModel("");
      });
    return () => { live = false; };
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [brand]);

  return (
    <form className="flt" action="/ilanlar" method="get" aria-label="İlan süz">
      <div className="flt-grid">
        <div className="fld">
          <label htmlFor="f-tur">İlan türü</label>
          <select id="f-tur" name="tur" defaultValue={values.tur}>
            <option value="">Hepsi</option>
            <option value="ucretsiz">Ücretsiz ilan</option>
            <option value="acik-artirma">Açık artırma</option>
          </select>
        </div>
        <div className="fld">
          <label htmlFor="f-sinif">Araç sınıfı</label>
          <select id="f-sinif" name="sinif" value={vt} onChange={(e) => setVt(e.target.value)}>
            <option value="">Hepsi</option>
            {types.map((t) => <option key={t.code} value={t.code}>{t.label}</option>)}
          </select>
        </div>
        <div className="fld">
          <label htmlFor="f-il">İl</label>
          <select id="f-il" name="il" defaultValue={values.il}>
            <option value="">Tüm iller</option>
            {cities.map((c) => <option key={c.id} value={c.id}>{c.name}</option>)}
          </select>
        </div>
        <div className="fld">
          <label htmlFor="f-marka">Marka</label>
          <select id="f-marka" name="marka" value={brand} onChange={(e) => setBrand(e.target.value)}>
            <option value="">Tüm markalar</option>
            {brands.map((b) => <option key={b.id} value={b.id}>{b.name}</option>)}
          </select>
        </div>
        <div className="fld">
          <label htmlFor="f-model">Model</label>
          <select id="f-model" name="model" value={model} onChange={(e) => setModel(e.target.value)} disabled={!brand}>
            <option value="">{brand ? "Tüm modeller" : "Önce marka seç"}</option>
            {models.map((m) => <option key={m.id} value={m.id}>{m.name}</option>)}
          </select>
        </div>
        <div className="fld">
          <label htmlFor="f-ymin">Model yılı</label>
          <div className="flt-pair">
            <input id="f-ymin" name="yil_min" inputMode="numeric" placeholder="En az" defaultValue={values.yil_min} aria-label="En düşük model yılı" />
            <input name="yil_max" inputMode="numeric" placeholder="En çok" defaultValue={values.yil_max} aria-label="En yüksek model yılı" />
          </div>
        </div>
        <div className="fld">
          <label htmlFor="f-km">En çok kilometre</label>
          <input id="f-km" name="km_max" inputMode="numeric" placeholder="Örn. 150000" defaultValue={values.km_max} />
        </div>
        <div className="fld">
          <label htmlFor="f-pmin">Fiyat (₺)</label>
          <div className="flt-pair">
            <input id="f-pmin" name="fiyat_min" inputMode="numeric" placeholder="En az" defaultValue={values.fiyat_min} aria-label="En düşük fiyat" />
            <input name="fiyat_max" inputMode="numeric" placeholder="En çok" defaultValue={values.fiyat_max} aria-label="En yüksek fiyat" />
          </div>
        </div>
        <div className="fld">
          <label htmlFor="f-sirala">Sıralama</label>
          <select id="f-sirala" name="sirala" defaultValue={values.sirala}>
            <option value="yeni">En yeni</option>
            <option value="ucuz">Fiyat: düşükten yükseğe</option>
            <option value="pahali">Fiyat: yüksekten düşüğe</option>
          </select>
        </div>
      </div>
      <div className="flt-act">
        <button type="submit" className="btn btn-n">İlanları göster</button>
        <Link href="/ilanlar" className="btn btn-o">Süzmeyi temizle</Link>
      </div>
    </form>
  );
}
