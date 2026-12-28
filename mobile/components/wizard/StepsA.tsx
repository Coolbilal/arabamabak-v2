import { useEffect, useState } from "react";
import { Text, View } from "react-native";
import PaintEdit, { emptyParts, type PaintValue } from "@/components/PaintEdit";
import PickerField from "@/components/PickerField";
import { ErrorText, Field, Info } from "@/components/ui";
import { call, type Named, type Opt, type StepProps } from "@/lib/listing";
import { PART_IDS, type PartStatus } from "@/lib/paint";
import { H2, Nav, Radio, Sub, digits } from "./common";

// ---------- 1) Plaka ve araç kimliği (test aşaması: marka, model, yıl seçilir) ----------
export function StepPlate({ d, reload, next, back }: StepProps) {
  const [plate, setPlate] = useState("");
  const [brands, setBrands] = useState<Named[]>([]);
  const [models, setModels] = useState<Named[]>([]);
  const [brand, setBrand] = useState(""); const [model, setModel] = useState(""); const [year, setYear] = useState("");
  const [busy, setBusy] = useState(false); const [err, setErr] = useState("");

  useEffect(() => { if (!d.plateVerified) void call<Named[]>("list_brands", { p_vehicle_type: d.vehicleType }).then((r) => setBrands(r.data ?? [])); }, [d.vehicleType, d.plateVerified]);
  useEffect(() => {
    setModel(""); setModels([]);
    if (brand) void call<Named[]>("list_models", { p_brand: Number(brand), p_vehicle_type: d.vehicleType }).then((r) => setModels(r.data ?? []));
  }, [brand, d.vehicleType]);

  async function verify() {
    setErr("");
    const pl = plate.toUpperCase().replace(/\s/g, "");
    if (!/^[0-9]{2}[A-Z]{1,3}[0-9]{2,4}$/.test(pl)) return setErr("Plaka biçimi geçersiz. Örnek: 34ABC123");
    if (!brand || !model) return setErr("Marka ve modeli seç.");
    const y = Number(year);
    if (!Number.isInteger(y) || y < 1950 || y > new Date().getFullYear() + 1) return setErr("Model yılını doğru yaz.");
    setBusy(true);
    const { error } = await call("verify_plate_test", { p_id: d.id, p_plate: pl, p_brand_id: Number(brand), p_model_id: Number(model), p_year: y });
    if (error) { setBusy(false); return setErr(error); }
    await reload(); setBusy(false);
  }

  if (d.plateVerified) {
    return (
      <View>
        <H2>Araç doğrulandı</H2>
        <Info>Plaka doğrulandı. Marka, model ve model yılı doğrulamadan gelir, değiştirilemez. Plaka ilan sayfasında yazı olarak gösterilmez.</Info>
        <Text style={{ fontSize: 16, marginVertical: 8 }}>{d.brand} {d.model} · {d.modelYear}</Text>
        <Nav onNext={next} />
      </View>
    );
  }
  return (
    <View>
      <H2>Plaka ve araç kimliği</H2>
      <Info>Şu an test aşamasındayız: gerçek EİDS bağlantısı yokken marka, model ve yılı sen seçersin. Canlıda bu bilgiler doğrulamadan otomatik gelecek.</Info>
      {err ? <ErrorText>{err}</ErrorText> : null}
      <Field label="Plaka" value={plate} onChangeText={(x) => setPlate(x.toUpperCase())} placeholder="34ABC123" autoCapitalize="characters" />
      <PickerField label="Marka" value={brand} options={brands} onChange={setBrand} />
      <PickerField label="Model" value={model} options={models} onChange={setModel} disabled={!brand} placeholder={brand ? "Seç" : "Önce marka seç"} />
      <Field label="Model yılı" value={year} onChangeText={(x) => setYear(digits(x, 4))} placeholder="2018" keyboardType="number-pad" />
      <Nav busy={busy} label="Doğrula" back={back} onNext={verify} />
    </View>
  );
}

// ---------- 2) Araç bilgileri ----------
export function StepInfo({ d, patch, next, back }: StepProps) {
  const moto = d.vehicleType === "motorsiklet_utv_atv";
  const [o, setO] = useState<Record<string, Opt[]>>({});
  const [subs, setSubs] = useState<Named[]>([]);
  const [subOther, setSubOther] = useState(false);
  const [f, setF] = useState({ sub: d.subModelName, engine: d.engine, fuel: d.fuel, gear: d.gear, body: d.body, drive: d.drive, color: d.color, km: d.km });
  const [busy, setBusy] = useState(false); const [err, setErr] = useState("");

  useEffect(() => {
    (async () => {
      const groups = ["fuel", "gear", "body", "drive", "color", moto ? "engine_moto" : "engine_car"];
      const res = await Promise.all(groups.map((g) => call<Opt[]>("list_options", { p_group: g })));
      setO(Object.fromEntries(groups.map((g, i) => [g, res[i].data ?? []])));
      if (d.modelId) {
        const list = (await call<Named[]>("list_sub_models", { p_model: d.modelId })).data ?? [];
        setSubs(list);
        if (d.subModelName && !list.some((x) => x.name === d.subModelName)) setSubOther(true);
      }
    })();
  }, [moto, d.modelId]); // eslint-disable-line react-hooks/exhaustive-deps

  const opts = (g: string) => (o[g] ?? []).map((x) => ({ id: x.code, name: x.label }));

  async function save() {
    setErr("");
    const km = Number(f.km);
    if (f.km === "" || !Number.isInteger(km) || km < 0 || km > 3000000) return setErr("Kilometreyi doğru yaz.");
    if (!f.fuel || !f.gear || !f.body || !f.color) return setErr("Yakıt, vites, kasa tipi ve rengi seç.");
    setBusy(true);
    const data: Record<string, unknown> = { km, fuel: f.fuel, gear: f.gear, body: f.body, color: f.color };
    if (f.sub.trim()) data.sub_model_name = f.sub.trim();
    if (f.engine) data.engine = f.engine;
    if (f.drive) data.drive = f.drive;
    const { error } = await call("update_listing_draft", { p_id: d.id, p_data: data });
    setBusy(false);
    if (error) return setErr(error);
    patch({ subModelName: f.sub, engine: f.engine, fuel: f.fuel, gear: f.gear, body: f.body, drive: f.drive, color: f.color, km: f.km });
    next();
  }

  return (
    <View>
      <H2>Araç bilgileri</H2>
      <Sub>{d.brand} {d.model} · {d.modelYear}</Sub>
      {err ? <ErrorText>{err}</ErrorText> : null}
      {subs.length > 0 ? (
        <PickerField label="Alt model / paket (isteğe bağlı)" value={subOther ? "__other" : f.sub}
          options={[...subs.map((x) => ({ id: x.name, name: x.name })), { id: "__other", name: "Listede yok, kendim yazacağım" }]}
          onChange={(v) => { if (v === "__other") { setSubOther(true); setF({ ...f, sub: "" }); } else { setSubOther(false); setF({ ...f, sub: v }); } }} />
      ) : null}
      {subs.length === 0 || subOther ? (
        <Field label={subs.length === 0 ? "Alt model / paket (isteğe bağlı)" : "Alt model / paket"} value={f.sub} maxLength={80}
          onChangeText={(x) => setF({ ...f, sub: x })} placeholder="Örn. 1.6 TDI Comfortline"
          hint={subs.length === 0 ? "Bu model için hazır liste yok, kendin yazabilirsin." : undefined} autoCapitalize="sentences" />
      ) : null}
      <PickerField label="Yakıt" value={f.fuel} options={opts("fuel")} onChange={(v) => setF({ ...f, fuel: v })} />
      <PickerField label="Vites" value={f.gear} options={opts("gear")} onChange={(v) => setF({ ...f, gear: v })} />
      <PickerField label="Kasa tipi" value={f.body} options={opts("body")} onChange={(v) => setF({ ...f, body: v })} />
      <PickerField label="Renk" value={f.color} options={opts("color")} onChange={(v) => setF({ ...f, color: v })} />
      <PickerField label={(moto ? "Motor hacmi" : "Motor") + " (isteğe bağlı)"} value={f.engine} options={[{ id: "", name: "Seçme" }, ...opts(moto ? "engine_moto" : "engine_car")]} onChange={(v) => setF({ ...f, engine: v })} />
      <PickerField label="Çekiş (isteğe bağlı)" value={f.drive} options={[{ id: "", name: "Seçme" }, ...opts("drive")]} onChange={(v) => setF({ ...f, drive: v })} />
      <Field label="Kilometre" value={f.km} onChangeText={(x) => setF({ ...f, km: digits(x, 7) })} keyboardType="number-pad" />
      <Nav busy={busy} back={back} onNext={save} />
    </View>
  );
}

// ---------- 3) Konum ----------
export function StepLocation({ d, patch, next, back }: StepProps) {
  const [cities, setCities] = useState<Named[]>([]);
  const [districts, setDistricts] = useState<Named[]>([]);
  const [city, setCity] = useState(d.cityId ? String(d.cityId) : "");
  const [district, setDistrict] = useState(d.districtId ? String(d.districtId) : "");
  const [busy, setBusy] = useState(false); const [err, setErr] = useState("");

  useEffect(() => { void call<Named[]>("list_cities").then((r) => setCities(r.data ?? [])); }, []);
  useEffect(() => {
    setDistricts([]);
    if (city) void call<Named[]>("list_districts", { p_city: Number(city) }).then((r) => setDistricts(r.data ?? []));
  }, [city]);

  async function save() {
    setErr("");
    if (!city || !district) return setErr("İl ve ilçeyi seç.");
    setBusy(true);
    const { error } = await call("update_listing_draft", { p_id: d.id, p_data: { city_id: Number(city), district_id: Number(district) } });
    setBusy(false);
    if (error) return setErr(error);
    patch({ cityId: Number(city), districtId: Number(district) });
    next();
  }
  return (
    <View>
      <H2>Aracın bulunduğu yer</H2>
      {err ? <ErrorText>{err}</ErrorText> : null}
      <PickerField label="İl" value={city} options={cities} onChange={(v) => { setCity(v); setDistrict(""); }} />
      <PickerField label="İlçe" value={district} options={districts} onChange={setDistrict} disabled={!city} placeholder={city ? "Seç" : "Önce il seç"} />
      <Nav busy={busy} back={back} onNext={save} />
    </View>
  );
}

// ---------- 4) Boya, değişen ve tramer ----------
export function StepCondition({ d, patch, next, back }: StepProps) {
  const [parts, setParts] = useState<PaintValue>(emptyParts());
  const [tr, setTr] = useState(d.tramerStatus);
  const [amount, setAmount] = useState(d.tramerAmount);
  const [busy, setBusy] = useState(false); const [err, setErr] = useState("");

  useEffect(() => {
    if (!d.paintSaved) return;
    void call<{ paint_parts: Record<string, PartStatus> }>("get_listing", { p_id: d.id }).then((r) => {
      const pp = r.data?.paint_parts;
      if (pp) setParts((o) => ({ ...o, ...Object.fromEntries(PART_IDS.filter((p) => pp[p]).map((p) => [p, pp[p]])) }));
    });
  }, [d.id, d.paintSaved]);

  async function save() {
    setErr("");
    if (!tr) return setErr("Tramer kaydı durumunu seç.");
    const amt = Number(amount.replace(/\./g, ""));
    if (tr === "yes" && (!amount || !Number.isFinite(amt) || amt < 0)) return setErr("Tramer tutarını yaz.");
    setBusy(true);
    const r1 = await call("set_listing_paint_parts", { p_id: d.id, p_parts: parts });
    if (r1.error) { setBusy(false); return setErr(r1.error); }
    const data: Record<string, unknown> = { tramer_status: tr };
    if (tr === "yes") data.tramer_amount = amt;
    const r2 = await call("update_listing_draft", { p_id: d.id, p_data: data });
    setBusy(false);
    if (r2.error) return setErr(r2.error);
    patch({ paintSaved: true, tramerStatus: tr, tramerAmount: tr === "yes" ? String(amt) : "" });
    next();
  }
  return (
    <View>
      <H2>Boya ve değişen durumu</H2>
      <Sub>Dokunmadığın parçalar orijinal sayılır. Gerçeğe uygun işaretlemek alıcı güveni için önemli.</Sub>
      {err ? <ErrorText>{err}</ErrorText> : null}
      <PaintEdit value={parts} onChange={setParts} />
      <Text style={{ fontSize: 16, fontWeight: "800", marginTop: 14, marginBottom: 8, color: "#14295A" }}>Tramer (hasar) kaydı</Text>
      <Radio on={tr === "none"} title="Yok" onPress={() => setTr("none")} />
      <Radio on={tr === "yes"} title="Var" onPress={() => setTr("yes")} />
      <Radio on={tr === "unknown"} title="Bilmiyorum" onPress={() => setTr("unknown")} />
      {tr === "yes" ? <Field label="Tramer tutarı (₺)" value={amount} onChangeText={(x) => setAmount(digits(x, 9))} keyboardType="number-pad" /> : null}
      <Nav busy={busy} back={back} onNext={save} />
    </View>
  );
}
