import { useEffect, useState } from "react";
import { ScrollView, StyleSheet, Switch, Text, View } from "react-native";
import { Card, Loading } from "@/components/ui";
import { getVibrate, setVibrate } from "@/lib/prefs";
import { useTheme } from "@/lib/theme";

// Uygulama ayarları: bu telefona özeldir, hesaba yazılmaz.
export default function Prefs() {
  const t = useTheme();
  const [vib, setVib] = useState<boolean | null>(null);
  useEffect(() => { void getVibrate().then(setVib); }, []);
  if (vib === null) return <Loading />;
  return (
    <ScrollView contentContainerStyle={{ padding: 16 }}>
      <Card>
        <Text style={[s.h, { color: t.navy }]}>Açık artırma</Text>
        <View style={s.sw}>
          <Text style={s.swt}>Teklifim geçilince telefon titresin.</Text>
          <Switch value={vib} onValueChange={(v) => { setVib(v); void setVibrate(v); }} />
        </View>
        <Text style={s.hint}>Bu tercih yalnızca bu telefonda geçerlidir.</Text>
      </Card>
    </ScrollView>
  );
}

const s = StyleSheet.create({
  h: { fontSize: 18, fontWeight: "800", marginBottom: 10 },
  sw: { flexDirection: "row", alignItems: "center", justifyContent: "space-between", gap: 12 },
  swt: { flex: 1, fontSize: 15, color: "#374151" },
  hint: { fontSize: 12, color: "#6B7280", marginTop: 8 },
});
