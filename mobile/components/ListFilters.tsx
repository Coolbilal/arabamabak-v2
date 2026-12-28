import { useEffect, useState } from "react";
import { Pressable, StyleSheet, Text, TextInput, View } from "react-native";
import PickerField from "@/components/PickerField";
import { listBrands, listCities, listModels, listVehicleTypes, type Named, type VehicleTypeInfo } from "@/lib/api";
import { useTheme } from "@/lib/theme";

// Liste ekranlarının süzgeç paneli (ücretsiz ilanlar, canlı ve yaklaşan açık artırmalar).
export type ListMode = "free" | "live" | "upcoming";

export type Filters = {
  vt: string; city: string; brand: string; model: string;
  yearMin: string; yearMax: string; kmMax: string; priceMin: string; priceMax: string; sort: string;
  cityName: string; brandName: string; modelName: string; // açık artırma listesi ekranda adla süzülür
};

export const EMPTY_FILTERS: Filters = {
  vt: "", city: "", brand: "", model: "", yearMin: "", yearMax: "", kmMax: "", priceMin: "", priceMax: "", sort: "",
  cityName: "", brandName: "", modelName: "",
};

export const toNum = (x: string): number | undefined => {
  const d = x.replace(/\D/g, "");
  return d ? Number(d) : undefined;
};

// Sıralama dışındaki kaç süzgeç açık (düğmedeki sayı için)
export function activeCount(f: Filters): number {
  return [f.vt, f.city, f.brand, f.model, f.yearMin, f.yearMax, f.kmMax, f.priceMin, f.priceMax].filter((x) => x !== "").length;
}

const SORTS: Record<ListMode, { v: string; l: string }[]> = {
  free: [{ v: "newest", l: "En yeni" }, { v: "price_asc", l: "Fiyat ↑" }, { v: "price_desc", l: "Fiyat ↓" }],
  live: [{ v: "time", l: "Bitişi yakın" }, { v: "price_asc", l: "Fiyat ↑" }, { v: "price_desc", l: "Fiyat ↓" }],
  upcoming: [{ v: "time", l: "Başlangıcı yakın" }, { v: "price_asc", l: "Fiyat ↑" }, { v: "price_desc", l: "Fiyat ↓" }],
};
export const defaultSort = (mode: ListMode) => SORTS[mode][0].v;

const ALL = { id: "", name: "Hepsi" };

function Range({ label, a, b, onA, onB, phA, phB }: { label: string; a: string; b: string; onA: (x: string) => void; onB: (x: string) => void; phA: string; phB: string }) {
  const t = useTheme();
  return (
    <View style={s.fld}>
      <Text style={[s.label, { color: t.navy }]}>{label}</Text>
      <View style={s.pair}>
        <TextInput value={a} onChangeText={onA} placeholder={phA} placeholderTextColor="#8A8F98" keyboardType="number-pad" style={s.input} />
        <Text style={s.dash}>–</Text>
        <TextInput value={b} onChangeText={onB} placeholder={phB} placeholderTextColor="#8A8F98" keyboardType="number-pad" style={s.input} />
      </View>
    </View>
  );
}

export function FilterPanel({ mode, applied, onApply, onClose }: {
  mode: ListMode; applied: Filters; onApply: (f: Filters) => void; onClose: () => void;
}) {
  const t = useTheme();
  const [d, setD] = useState<Filters>(applied);
  const [types, setTypes] = useState<VehicleTypeInfo[]>([]);
  const [cities, setCities] = useState<Named[]>([]);
  const [brands, setBrands] = useState<Named[]>([]);
  const [models, setModels] = useState<Named[]>([]);

  useEffect(() => {
    let live = true;
    void Promise.all([listVehicleTypes(), listCities()]).then(([v, c]) => { if (live) { setTypes(v); setCities(c); } });
    return () => { live = false; };
  }, []);
  // Araç sınıfı seçilince marka ve model listeleri o sınıfa göre daralır
  useEffect(() => {
    let live = true;
    void listBrands(d.vt || null).then((r) => { if (live) setBrands(r); });
    return () => { live = false; };
  }, [d.vt]);
  useEffect(() => {
    let live = true;
    setModels([]);
    if (d.brand) void listModels(Number(d.brand), d.vt || null).then((r) => { if (live) setModels(r); });
    return () => { live = false; };
  }, [d.brand, d.vt]);

  const set = (patch: Partial<Filters>) => setD((x) => ({ ...x, ...patch }));
  const allowed = types.filter((x) => (mode === "free" ? x.allow_free : x.allow_auction));
  const nameOf = (list: Named[], id: string) => list.find((x) => String(x.id) === id)?.name ?? "";

  const apply = () => {
    onApply({
      ...d, sort: d.sort || defaultSort(mode),
      cityName: nameOf(cities, d.city), brandName: nameOf(brands, d.brand), modelName: nameOf(models, d.model),
    });
    onClose();
  };
  const clear = () => { const c = { ...EMPTY_FILTERS, sort: defaultSort(mode) }; setD(c); onApply(c); onClose(); };

  return (
    <View style={s.panel}>
      <PickerField label="Araç sınıfı" value={d.vt} options={[ALL, ...allowed.map((x) => ({ id: x.code, name: x.label }))]}
        onChange={(v) => set({ vt: v, brand: "", model: "" })} placeholder="Hepsi" />
      <PickerField label="İl" value={d.city} options={[ALL, ...cities]} onChange={(v) => set({ city: v })} placeholder="Hepsi" />
      <PickerField label="Marka" value={d.brand} options={[ALL, ...brands]} onChange={(v) => set({ brand: v, model: "" })} placeholder="Hepsi" />
      <PickerField label="Model" value={d.model} options={[ALL, ...models]} onChange={(v) => set({ model: v })} placeholder={d.brand ? "Hepsi" : "Önce marka seç"} disabled={!d.brand} />
      <Range label="Model yılı" a={d.yearMin} b={d.yearMax} onA={(x) => set({ yearMin: x })} onB={(x) => set({ yearMax: x })} phA="En az" phB="En çok" />
      <View style={s.fld}>
        <Text style={[s.label, { color: t.navy }]}>En çok kilometre</Text>
        <TextInput value={d.kmMax} onChangeText={(x) => set({ kmMax: x })} placeholder="Örn. 150000" placeholderTextColor="#8A8F98" keyboardType="number-pad" style={s.input} />
      </View>
      <Range label="Fiyat (₺)" a={d.priceMin} b={d.priceMax} onA={(x) => set({ priceMin: x })} onB={(x) => set({ priceMax: x })} phA="En az" phB="En çok" />
      <Text style={[s.label, { color: t.navy }]}>Sıralama</Text>
      <View style={s.chips}>
        {SORTS[mode].map((o) => {
          const on = (d.sort || defaultSort(mode)) === o.v;
          return (
            <Pressable key={o.v} accessibilityRole="button" onPress={() => set({ sort: o.v })}
              style={[s.chip, on ? { backgroundColor: t.navy, borderColor: t.navy } : { borderColor: "#C9CDD4" }]}>
              <Text style={[s.chipTxt, { color: on ? "#fff" : "#374151" }]}>{o.l}</Text>
            </Pressable>
          );
        })}
      </View>
      <View style={s.btns}>
        <Pressable accessibilityRole="button" onPress={clear} style={[s.btn, { borderWidth: 1.5, borderColor: t.navy }]}>
          <Text style={[s.btnTxt, { color: t.navy }]}>Temizle</Text>
        </Pressable>
        <Pressable accessibilityRole="button" onPress={apply} style={[s.btn, { backgroundColor: t.accent }]}>
          <Text style={[s.btnTxt, { color: "#111" }]}>Uygula</Text>
        </Pressable>
      </View>
    </View>
  );
}

const s = StyleSheet.create({
  panel: { backgroundColor: "#fff", borderRadius: 14, borderWidth: 1, borderColor: "#E5E7EB", padding: 14, marginBottom: 12 },
  fld: { marginBottom: 12 },
  label: { fontSize: 14, fontWeight: "600", marginBottom: 4 },
  pair: { flexDirection: "row", alignItems: "center", gap: 8 },
  dash: { fontSize: 16, color: "#6B7280" },
  input: { flex: 1, borderWidth: 1, borderColor: "#C9CDD4", borderRadius: 10, paddingHorizontal: 12, paddingVertical: 11, fontSize: 16, color: "#111", backgroundColor: "#fff" },
  chips: { flexDirection: "row", flexWrap: "wrap", gap: 8, marginBottom: 14 },
  chip: { borderWidth: 1.5, borderRadius: 20, paddingHorizontal: 14, paddingVertical: 7, backgroundColor: "#fff" },
  chipTxt: { fontSize: 14, fontWeight: "700" },
  btns: { flexDirection: "row", gap: 10 },
  btn: { flex: 1, borderRadius: 12, paddingVertical: 13, alignItems: "center" },
  btnTxt: { fontSize: 16, fontWeight: "800" },
});
