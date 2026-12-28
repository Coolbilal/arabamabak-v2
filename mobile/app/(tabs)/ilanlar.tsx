import { router } from "expo-router";
import { Pressable, ScrollView, StyleSheet, Text, View } from "react-native";
import { useTheme } from "@/lib/theme";

// İlanlar: üç büyük düğme. Açık artırma iki alt düğmeye ayrılır; her biri kendi süzgeçli listesini açar.
export default function ListingsMenu() {
  const t = useTheme();
  const go = (type: "live" | "upcoming" | "free") => router.push({ pathname: "/liste", params: { type } });
  return (
    <ScrollView contentContainerStyle={{ padding: 14, gap: 14 }}>
      <View style={[s.group, { borderColor: t.navy }]}>
        <View style={[s.groupHead, { backgroundColor: t.table_head }]}>
          <Text style={s.groupIcon}>⏱</Text>
          <Text style={[s.groupTitle, { color: t.navy }]}>Açık artırma ilanları</Text>
        </View>
        <View style={s.subRow}>
          <Pressable accessibilityRole="button" onPress={() => go("live")} style={[s.sub, { borderColor: "#C9D3E8" }]}>
            <View style={[s.dot, { backgroundColor: t.live_color }]} />
            <Text style={[s.subTxt, { color: t.navy }]}>Açık artırması devam eden araçlar</Text>
            <Text style={[s.subArrow, { color: t.navy }]}>›</Text>
          </Pressable>
          <Pressable accessibilityRole="button" onPress={() => go("upcoming")} style={[s.sub, { borderColor: "#C9D3E8" }]}>
            <View style={[s.dot, { backgroundColor: t.start_color }]} />
            <Text style={[s.subTxt, { color: t.navy }]}>Açık artırması yaklaşan araçlar</Text>
            <Text style={[s.subArrow, { color: t.navy }]}>›</Text>
          </Pressable>
        </View>
      </View>

      <Pressable accessibilityRole="button" onPress={() => go("free")} style={[s.wide, { backgroundColor: t.navy }]}>
        <Text style={s.wideIcon}>☰</Text>
        <Text style={[s.wideTxt, { color: "#fff" }]}>Ücretsiz ilanlar</Text>
        <Text style={[s.wideArrow, { color: "#fff" }]}>›</Text>
      </Pressable>

      <Pressable accessibilityRole="button" onPress={() => router.push("/ekspertiz-cins")} style={[s.wide, { backgroundColor: t.hero_bg, borderWidth: 2, borderColor: t.accent }]}>
        <Text style={s.wideIcon}>🔧</Text>
        <Text style={[s.wideTxt, { color: t.navy }]}>Ekspertiz yaptır</Text>
        <Text style={[s.wideArrow, { color: t.navy }]}>›</Text>
      </Pressable>
    </ScrollView>
  );
}

const s = StyleSheet.create({
  group: { borderWidth: 2, borderRadius: 16, overflow: "hidden", backgroundColor: "#fff" },
  groupHead: { flexDirection: "row", alignItems: "center", paddingHorizontal: 16, paddingVertical: 16 },
  groupIcon: { fontSize: 22, marginRight: 12 },
  groupTitle: { flex: 1, fontSize: 19, fontWeight: "800" },
  subRow: { padding: 12, gap: 10 },
  sub: { flexDirection: "row", alignItems: "center", borderRadius: 12, borderWidth: 1.5, backgroundColor: "#fff", paddingHorizontal: 14, paddingVertical: 15 },
  dot: { width: 10, height: 10, borderRadius: 5, marginRight: 12 },
  subTxt: { flex: 1, fontSize: 16, fontWeight: "700" },
  subArrow: { fontSize: 26, fontWeight: "700" },
  wide: { flexDirection: "row", alignItems: "center", borderRadius: 16, paddingHorizontal: 16, paddingVertical: 22 },
  wideIcon: { fontSize: 22, marginRight: 12 },
  wideTxt: { flex: 1, fontSize: 19, fontWeight: "800" },
  wideArrow: { fontSize: 28, fontWeight: "700" },
});
