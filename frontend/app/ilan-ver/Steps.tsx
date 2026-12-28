"use client";
import { useEffect, useRef, useState, type FormEvent } from "react";
import PaintSchema from "@/components/PaintSchema";
import { inTurkey, PlacePicker } from "@/components/PlacePicker";
import { emptyParts, PART_IDS, type PartId, type PartStatus } from "@/lib/paint/schema";
import { rpc, type Named, type Opt } from "@/lib/listing/api";
import type { Ctx } from "./types";

export function Nav({ back, busy, label = "Devam" }: { back?: () => void; busy?: boolean; label?: string }) {
  return (
    <div className="wiz-nav">
      {back ? <button type="button" className="btn btn-ghost" onClick={back}>Geri</button> : <span />}
      <button type="submit" className="btn btn-p" disabled={busy}>{busy ? "Kaydediliyor…" : label}</button>
    </div>
  );
}

const Err = ({ m }: { m: string | null }) => (m ? <div className="alert alert-err" role="alert">{m}</div> : null);

// ---------- 1) Plaka ve araç kimliği ----------
export function StepPlate({ sb, d, reload, next, back }: Ctx) {
  const [plate, setPlate] = useState("");
  const [brands, setBrands] = useState<Named[]>([]);
  const [models, setModels] = useState<Named[]>([]);
  const [brand, setBrand] = useState("");
  const [model, setModel] = useState("");
  const [year, setYear] = useState("");
  const [busy, setBusy] = useState(false);
  const [err, setErr] = useState<string | null>(null);

  useEffect(() => { if (!d.plateVerified) rpc<Named[]>(sb, "list_brands", { p_vehicle_type: d.vehicleType }).then((r) => setBrands(r.data ?? [])); }, [sb, d.vehicleType, d.plateVerified]);
  useEffect(() => {
    setModel(""); setModels([]);
    if (brand) rpc<Named[]>(sb, "list_models", { p_brand: Number(brand), p_vehicle_type: d.vehicleType }).then((r) => setModels(r.data ?? []));
  }, [sb, brand, d.vehicleType]);

  async function verify(e: FormEvent) {
    e.preventDefault(); setErr(null);
    const pl = plate.toUpperCase().replace(/\s/g, "");
    if (!/^[0-9]{2}[A-Z]{1,3}[0-9]{2,4}$/.test(pl)) return setErr("Plaka biçimi geçersiz. Örnek: 34ABC123");
    if (!brand || !model) return setErr("Marka ve modeli seç.");
    const y = Number(year);
    if (!Number.isInteger(y) || y < 1950 || y > new Date().getFullYear() + 1) return setErr("Model yılını doğru yaz.");
    setBusy(true);
    const { error } = await rpc(sb, "verify_plate_test", { p_id: d.id, p_plate: pl, p_brand_id: Number(brand), p_model_id: Number(model), p_year: y });
    if (error) { setBusy(false); return setErr(error); }
    await reload(); setBusy(false);
  }

  if (d.plateVerified) {
    return (
      <div>
        <h2>Araç doğrulandı</h2>
        <div className="alert alert-ok">Plaka doğrulandı. Marka, model ve model yılı doğrulamadan gelir, değiştirilemez. Plaka ilan sayfasında yazı olarak gösterilmez.</div>
        <dl className="sum"><dt>Marka</dt><dd>{d.brand}</dd><dt>Model</dt><dd>{d.model}</dd><dt>Model yılı</dt><dd>{d.modelYear}</dd></dl>
        <div className="wiz-nav"><span /><button type="button" className="btn btn-p" onClick={next}>Devam</button></div>
      </div>
    );
  }
  return (
    <form onSubmit={verify} noValidate>
      <h2>Plaka ve araç kimliği</h2>
      <div className="alert alert-info">Şu an test aşamasındayız: gerçek EİDS bağlantısı yokken marka, model ve yılı sen seçersin. Canlıda bu bilgiler doğrulamadan otomatik gelecek.</div>
      <Err m={err} />
      <div className="fld"><label htmlFor="pl">Plaka</label>
        <input id="pl" value={plate} onChange={(e) => setPlate(e.target.value.toUpperCase())} placeholder="34ABC123" autoComplete="off" /></div>
      <div className="grid2">
        <div className="fld"><label htmlFor="br">Marka</label>
          <select id="br" value={brand} onChange={(e) => setBrand(e.target.value)}><option value="">Seç</option>{brands.map((b) => <option key={b.id} value={b.id}>{b.name}</option>)}</select></div>
        <div className="fld"><label htmlFor="mo">Model</label>
          <select id="mo" value={model} onChange={(e) => setModel(e.target.value)} disabled={!brand}><option value="">Seç</option>{models.map((m) => <option key={m.id} value={m.id}>{m.name}</option>)}</select></div>
      </div>
      <div className="fld"><label htmlFor="yr">Model yılı</label>
        <input id="yr" inputMode="numeric" value={year} onChange={(e) => setYear(e.target.value.replace(/\D/g, "").slice(0, 4))} placeholder="2018" /></div>
      <Nav busy={busy} label="Doğrula" back={back} />
    </form>
  );
}

// ---------- 2) Araç bilgileri ----------
export function StepInfo({ sb, d, patch, next, back }: Ctx) {
  const moto = d.vehicleType === "motorsiklet_utv_atv";
  const [o, setO] = useState<Record<string, Opt[]>>({});
  const [subs, setSubs] = useState<Named[]>([]);
  const [subOther, setSubOther] = useState(false);
  const [f, setF] = useState({ sub: d.subModelName, engine: d.engine, fuel: d.fuel, gear: d.gear, body: d.body, drive: d.drive, color: d.color, km: d.km });
  const [busy, setBusy] = useState(false);
  const [err, setErr] = useState<string | null>(null);

  useEffect(() => {
    (async () => {
      const groups = ["fuel", "gear", "body", "drive", "color", moto ? "engine_moto" : "engine_car"];
      const res = await Promise.all(groups.map((g) => rpc<Opt[]>(sb, "list_options", { p_group: g })));
      setO(Object.fromEntries(groups.map((g, i) => [g, res[i].data ?? []])));
      if (d.modelId) {
        const list = (await rpc<Named[]>(sb, "list_sub_models", { p_model: d.modelId })).data ?? [];
        setSubs(list);
        if (d.subModelName && !list.some((x) => x.name === d.subModelName)) setSubOther(true);
      }
    })();
  }, [sb, moto, d.modelId]);

  async function save(e: FormEvent) {
    e.preventDefault(); setErr(null);
    const km = Number(f.km);
    if (f.km === "" || !Number.isInteger(km) || km < 0 || km > 3000000) return setErr("Kilometreyi doğru yaz.");
    if (!f.fuel || !f.gear || !f.body || !f.color) return setErr("Yakıt, vites, kasa tipi ve rengi seç.");
    setBusy(true);
    const data: Record<string, unknown> = { km, fuel: f.fuel, gear: f.gear, body: f.body, color: f.color };
    if (f.sub.trim()) data.sub_model_name = f.sub.trim();
    if (f.engine) data.engine = f.engine;
    if (f.drive) data.drive = f.drive;
    const { error } = await rpc(sb, "update_listing_draft", { p_id: d.id, p_data: data });
    setBusy(false);
    if (error) return setErr(error);
    patch({ subModelName: f.sub, engine: f.engine, fuel: f.fuel, gear: f.gear, body: f.body, drive: f.drive, color: f.color, km: f.km });
    next();
  }

  const sel = (key: keyof typeof f, group: string, label: string, optional = false) => (
    <div className="fld"><label htmlFor={"f-" + key}>{label}{optional ? " (isteğe bağlı)" : ""}</label>
      <select id={"f-" + key} value={f[key]} onChange={(e) => setF({ ...f, [key]: e.target.value })}>
        <option value="">Seç</option>{(o[group] ?? []).map((x) => <option key={x.code} value={x.code}>{x.label}</option>)}</select></div>
  );
  return (
    <form onSubmit={save} noValidate>
      <h2>Araç bilgileri</h2>
      <p className="sub" style={{ marginTop: 0 }}>{d.brand} {d.model} · {d.modelYear}</p>
      <Err m={err} />
      <div className="fld"><label htmlFor="sub">Alt model / paket (isteğe bağlı)</label>
        {subs.length > 0 && (
          <select id="sub" value={subOther ? "__other" : f.sub} onChange={(e) => {
            if (e.target.value === "__other") { setSubOther(true); setF({ ...f, sub: "" }); }
            else { setSubOther(false); setF({ ...f, sub: e.target.value }); }
          }}>
            <option value="">Seç</option>
            {subs.map((x) => <option key={x.id} value={x.name}>{x.name}</option>)}
            <option value="__other">Listede yok, kendim yazacağım</option>
          </select>
        )}
        {(subs.length === 0 || subOther) && (
          <input id={subs.length === 0 ? "sub" : "sub-other"} value={f.sub} maxLength={80} onChange={(e) => setF({ ...f, sub: e.target.value })}
                 placeholder="Örn. 1.6 TDI Comfortline" aria-label="Alt model" />
        )}
        {subs.length === 0 && <small>Bu model için hazır liste yok, kendin yazabilirsin.</small>}</div>
      <div className="grid2">
        {sel("fuel", "fuel", "Yakıt")}
        {sel("gear", "gear", "Vites")}
        {sel("body", "body", "Kasa tipi")}
        {sel("color", "color", "Renk")}
        {sel("engine", moto ? "engine_moto" : "engine_car", moto ? "Motor hacmi" : "Motor", true)}
        {sel("drive", "drive", "Çekiş", true)}
      </div>
      <div className="fld"><label htmlFor="km">Kilometre</label>
        <input id="km" inputMode="numeric" value={f.km} onChange={(e) => setF({ ...f, km: e.target.value.replace(/\D/g, "").slice(0, 7) })} /></div>
      <Nav busy={busy} back={back} />
    </form>
  );
}

// ---------- 3) Konum ----------
export function StepLocation({ sb, d, patch, next, back }: Ctx) {
  const [cities, setCities] = useState<Named[]>([]);
  const [districts, setDistricts] = useState<Named[]>([]);
  const [city, setCity] = useState(d.cityId ? String(d.cityId) : "");
  const [district, setDistrict] = useState(d.districtId ? String(d.districtId) : "");
  const [address, setAddress] = useState(d.address);
  const [lat, setLat] = useState<number | null>(d.lat);
  const [lng, setLng] = useState<number | null>(d.lng);
  const [busy, setBusy] = useState(false);
  const [err, setErr] = useState<string | null>(null);
  // Üyenin kayıtlı adresi: ilan "kayıtlı adresim" ya da "araç başka adreste" diye seçilir
  type Prof = { city_id: number | null; district_id: number | null; address: string | null };
  const [prof, setProf] = useState<Prof | null | undefined>(undefined);
  const [mode, setMode] = useState<"saved" | "other">("other");
  const decided = useRef(false);
  const hasSaved = !!(prof && prof.city_id && prof.district_id && (prof.address ?? "").trim().length >= 10);

  useEffect(() => { rpc<Named[]>(sb, "list_cities").then((r) => setCities(r.data ?? [])); }, [sb]);
  useEffect(() => {
    setDistricts([]);
    if (city) rpc<Named[]>(sb, "list_districts", { p_city: Number(city) }).then((r) => setDistricts(r.data ?? []));
  }, [sb, city]);
  useEffect(() => { rpc<Prof>(sb, "my_profile").then((r) => setProf(r.data ?? null)); }, [sb]);

  // Profil yüklenince başlangıç seçimi bir kez belirlenir: taslak adresi profildekiyle aynıysa (ya da taslak boşsa) "kayıtlı adresim"
  useEffect(() => {
    if (prof === undefined || decided.current) return;
    decided.current = true;
    if (!prof || !hasSaved) { setMode("other"); return; }
    const same = d.address ? d.address.trim() === (prof.address ?? "").trim() && d.cityId === prof.city_id : true;
    if (!same) { setMode("other"); return; }
    setMode("saved");
    setCity(String(prof.city_id)); setDistrict(String(prof.district_id)); setAddress((prof.address ?? "").trim());
  }, [prof, hasSaved, d.address, d.cityId]);

  function choose(m: "saved" | "other") {
    if (m === mode) return;
    setMode(m); setErr(null);
    setLat(null); setLng(null); // adres değiştiği için pin yeniden işaretlenir
    if (m === "saved" && prof) { setCity(String(prof.city_id)); setDistrict(String(prof.district_id)); setAddress((prof.address ?? "").trim()); }
    else { setCity(""); setDistrict(""); setAddress(""); }
  }

  const hint = [districts.find((x) => String(x.id) === district)?.name, cities.find((c) => String(c.id) === city)?.name].filter(Boolean).join(", ");

  async function save(e: FormEvent) {
    e.preventDefault(); setErr(null);
    if (!city || !district) return setErr("İl ve ilçeyi seç.");
    if (address.trim().length < 10) return setErr("Açık adresi yaz (mahalle, sokak, bina no; en az 10 karakter).");
    if (lat == null || lng == null) return setErr("Haritada konumu işaretle: \"Adresi haritada bul\" düğmesine bas ya da haritaya dokun.");
    if (!inTurkey(lat, lng)) return setErr("İşaretlenen nokta Türkiye dışında görünüyor. Pini düzelt.");
    setBusy(true);
    const r1 = await rpc(sb, "update_listing_draft", { p_id: d.id, p_data: { city_id: Number(city), district_id: Number(district) } });
    if (r1.error) { setBusy(false); return setErr(r1.error); }
    const r2 = await rpc(sb, "set_listing_place", { p_id: d.id, p_address: address.trim(), p_lat: lat, p_lng: lng });
    setBusy(false);
    if (r2.error) return setErr(r2.error);
    patch({ cityId: Number(city), districtId: Number(district), address: address.trim(), lat, lng });
    next();
  }
  return (
    <form onSubmit={save} noValidate>
      <h2>Aracın bulunduğu yer</h2>
      <Err m={err} />
      {hasSaved && (
        <fieldset className="fld addr-mode">
          <legend>Aracın adresi</legend>
          <label className="chk"><input type="radio" name="addr-mode" checked={mode === "saved"} onChange={() => choose("saved")} /> Kayıtlı adresim</label>
          <label className="chk"><input type="radio" name="addr-mode" checked={mode === "other"} onChange={() => choose("other")} /> Araç başka adreste</label>
          {mode === "saved" && <small>Hesap bilgilerindeki adres kullanılır. Değiştirmek için Hesabım &gt; Hesap bilgilerim. Yalnızca haritadaki pini işaretlemen yeterli.</small>}
        </fieldset>
      )}
      <div className="grid2">
        <div className="fld"><label htmlFor="il">İl</label>
          <select id="il" value={city} disabled={mode === "saved"} onChange={(e) => { setCity(e.target.value); setDistrict(""); }}><option value="">Seç</option>{cities.map((c) => <option key={c.id} value={c.id}>{c.name}</option>)}</select></div>
        <div className="fld"><label htmlFor="ilce">İlçe</label>
          <select id="ilce" value={district} onChange={(e) => setDistrict(e.target.value)} disabled={!city || mode === "saved"}><option value="">Seç</option>{districts.map((x) => <option key={x.id} value={x.id}>{x.name}</option>)}</select></div>
      </div>
      <PlacePicker address={address} onAddress={setAddress} addressReadOnly={mode === "saved"} lat={lat} lng={lng} onPoint={(a, b) => { setLat(a); setLng(b); }} hint={hint}
        addressHelp="İlan sayfasında il, ilçe ve harita görünür. Açık adres yazısını yalnızca sen ve yetkili yönetici görür." />
      <Nav busy={busy} back={back} />
    </form>
  );
}

// ---------- 4) Boya, değişen ve tramer ----------
export function StepCondition({ sb, d, patch, next, back }: Ctx) {
  const [parts, setParts] = useState<Record<PartId, PartStatus>>(emptyParts());
  const [tr, setTr] = useState(d.tramerStatus);
  const [amount, setAmount] = useState(d.tramerAmount);
  const [busy, setBusy] = useState(false);
  const [err, setErr] = useState<string | null>(null);

  // Kayıtlı durumu yükle
  useEffect(() => {
    if (!d.paintSaved) return;
    rpc<{ paint_parts: Record<string, PartStatus> }>(sb, "get_listing", { p_id: d.id }).then((r) => {
      const pp = r.data?.paint_parts;
      if (pp) setParts((o) => ({ ...o, ...Object.fromEntries(PART_IDS.filter((p) => pp[p]).map((p) => [p, pp[p]])) }));
    });
  }, [sb, d.id, d.paintSaved]);

  async function save(e: FormEvent) {
    e.preventDefault(); setErr(null);
    if (!tr) return setErr("Tramer kaydı durumunu seç.");
    const amt = Number(amount.replace(/\./g, ""));
    if (tr === "yes" && (!amount || !Number.isFinite(amt) || amt < 0)) return setErr("Tramer tutarını yaz.");
    setBusy(true);
    const r1 = await rpc(sb, "set_listing_paint_parts", { p_id: d.id, p_parts: parts });
    if (r1.error) { setBusy(false); return setErr(r1.error); }
    const data: Record<string, unknown> = { tramer_status: tr };
    if (tr === "yes") data.tramer_amount = amt;
    const r2 = await rpc(sb, "update_listing_draft", { p_id: d.id, p_data: data });
    setBusy(false);
    if (r2.error) return setErr(r2.error);
    patch({ paintSaved: true, tramerStatus: tr, tramerAmount: tr === "yes" ? String(amt) : "" });
    next();
  }
  return (
    <form onSubmit={save} noValidate>
      <h2>Boya ve değişen durumu</h2>
      <p className="sub" style={{ marginTop: 0 }}>Dokunmadığın parçalar orijinal sayılır. Gerçeğe uygun işaretlemek alıcı güveni için önemli.</p>
      <Err m={err} />
      <PaintSchema value={parts} onChange={setParts} />
      <fieldset className="kind" style={{ marginTop: 24 }}>
        <legend>Tramer (hasar) kaydı</legend>
        {([["none", "Yok"], ["yes", "Var"], ["unknown", "Bilmiyorum"]] as const).map(([v, l]) => (
          <label key={v} className={"opt" + (tr === v ? " on" : "")}>
            <input type="radio" name="tr" checked={tr === v} onChange={() => setTr(v)} /><span>{l}</span></label>
        ))}
      </fieldset>
      {tr === "yes" && (
        <div className="fld"><label htmlFor="tra">Tramer tutarı (₺)</label>
          <input id="tra" inputMode="numeric" value={amount} onChange={(e) => setAmount(e.target.value.replace(/\D/g, "").slice(0, 9))} /></div>
      )}
      <Nav busy={busy} back={back} />
    </form>
  );
}
