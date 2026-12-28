import { Pressable, StyleSheet, Text, View } from "react-native";
import { useTheme } from "@/lib/theme";

// Hesabım menüsünde bir satır: ad, isteğe bağlı sayı rozeti ve ok.
export function MenuRow({ title, onPress, badge, danger }: { title: string; onPress: () => void; badge?: number; danger?: boolean }) {
  const t = useTheme();
  return (
    <Pressable accessibilityRole="button" onPress={onPress} style={({ pressed }) => [s.row, pressed && { backgroundColor: "#F3F4F6" }]}>
      <Text style={[s.t, { color: danger ? "#B42318" : "#111" }]}>{title}</Text>
      <View style={s.right}>
        {badge && badge > 0 ? <Text style={[s.badge, { backgroundColor: "#D92D20" }]}>{badge > 99 ? "99+" : badge}</Text> : null}
        <Text style={[s.arrow, { color: t.navy }]}>›</Text>
      </View>
    </Pressable>
  );
}

export function MenuGroup({ children }: { children: React.ReactNode }) {
  return <View style={s.group}>{children}</View>;
}

const s = StyleSheet.create({
  group: { backgroundColor: "#fff", borderRadius: 14, borderWidth: 1, borderColor: "#E5E7EB", marginBottom: 14, overflow: "hidden" },
  row: { flexDirection: "row", alignItems: "center", justifyContent: "space-between", paddingHorizontal: 16, minHeight: 52, borderBottomWidth: 1, borderBottomColor: "#F0F1F4" },
  t: { fontSize: 16, fontWeight: "600", flex: 1 },
  right: { flexDirection: "row", alignItems: "center", gap: 8 },
  badge: { color: "#fff", fontSize: 12, fontWeight: "800", paddingHorizontal: 7, paddingVertical: 2, borderRadius: 10, overflow: "hidden", minWidth: 22, textAlign: "center" },
  arrow: { fontSize: 24, fontWeight: "700" },
});
