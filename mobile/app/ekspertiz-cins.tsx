import { router } from "expo-router";
import { useEffect, useState } from "react";
import { Pressable, ScrollView, StyleSheet, Text, View } from "react-native";
import { Loading } from "@/components/ui";
import { listVehicleTypes, type VehicleTypeInfo } from "@/lib/api";
import { useTheme } from "@/lib/theme";

// Ekspertiz için hizmet verilen araç cinsleri. Ticari (kamyon, çekici, otobüs) ve motosiklet şimdilik yok.
// Değişecekse yalnızca bu liste güncellenir (sonra adminden ayarlanabilir hâle getirilecek).
export const EXPERTISE_TYPES = ["otomobil", "suv_pickup", "elektrikli", "minivan_panelvan"];

export default function ExpertiseType() {
  const t = useTheme();
  const [types, setTypes] = useState<VehicleTypeInfo[] | null>(null);
  useEffect(() => { void listVehicleTypes().then(setTypes); }, []);
  if (!types) return <Loading />;
  const list = EXPERTISE_TYPES.map((c) => types.find((x) => x.code === c)).filter((x): x is VehicleTypeInfo => !!x);
  return (
    <ScrollView contentContainerStyle={{ padding: 14, gap: 12 }}>
      <Text style={[s.head, { color: t.navy }]}>Ekspertiz yaptıracağın aracın cinsini seç</Text>
      {list.map((x) => (
        <Pressable key={x.code} accessibilityRole="button" onPress={() => router.push({ pathname: "/ekspertiz", params: { type: x.code } })}
          style={[s.btn, { backgroundColor: t.hero_bg, borderColor: t.accent }]}>
          <Text style={[s.txt, { color: t.navy }]}>{x.label}</Text>
          <Text style={[s.arrow, { color: t.navy }]}>›</Text>
        </Pressable>
      ))}
      <View style={s.note}>
        <Text style={s.noteTxt}>Şu an ticari araç (kamyon, kamyonet, çekici, otobüs) ve motosiklet için ekspertiz hizmeti vermiyoruz.</Text>
      </View>
    </ScrollView>
  );
}

const s = StyleSheet.create({
  head: { fontSize: 18, fontWeight: "800", marginBottom: 4 },
  btn: { flexDirection: "row", alignItems: "center", borderRadius: 14, borderWidth: 2, paddingHorizontal: 16, paddingVertical: 20 },
  txt: { flex: 1, fontSize: 18, fontWeight: "700" },
  arrow: { fontSize: 26, fontWeight: "700" },
  note: { backgroundColor: "#F3F4F6", borderRadius: 12, padding: 12, marginTop: 4 },
  noteTxt: { color: "#4B5563", fontSize: 14 },
});
