import { useMemo, useState } from "react";
import { FlatList, Modal, Pressable, StyleSheet, Text, TextInput, View } from "react-native";
import { SafeAreaView } from "react-native-safe-area-context";
import { useTheme } from "@/lib/theme";

// Açılır seçim kutusu: dokununca liste penceresi açılır, uzun listede arama yapılır (il, marka, model).
export default function PickerField({ label, value, options, onChange, placeholder = "Seç", disabled }: {
  label: string; value: string; options: { id: number | string; name: string }[]; onChange: (id: string) => void; placeholder?: string; disabled?: boolean;
}) {
  const t = useTheme();
  const [open, setOpen] = useState(false);
  const [q, setQ] = useState("");
  const cur = options.find((o) => String(o.id) === value);
  const list = useMemo(() => {
    const k = q.trim().toLocaleLowerCase("tr");
    return k ? options.filter((o) => o.name.toLocaleLowerCase("tr").includes(k)) : options;
  }, [options, q]);
  return (
    <View style={s.fld}>
      <Text style={[s.label, { color: t.navy }]}>{label}</Text>
      <Pressable accessibilityRole="button" accessibilityLabel={label} disabled={disabled} onPress={() => { setQ(""); setOpen(true); }}
        style={[s.box, disabled && { opacity: 0.5 }]}>
        <Text style={[s.val, !cur && { color: "#8A8F98" }]} numberOfLines={1}>{cur ? cur.name : placeholder}</Text>
        <Text style={s.arrow}>▾</Text>
      </Pressable>
      <Modal visible={open} animationType="slide" onRequestClose={() => setOpen(false)}>
        <SafeAreaView style={{ flex: 1, backgroundColor: "#fff" }}>
          <View style={[s.head, { borderBottomColor: t.navy }]}>
            <Text style={[s.title, { color: t.navy }]}>{label}</Text>
            <Text accessibilityRole="button" onPress={() => setOpen(false)} style={s.close}>Kapat</Text>
          </View>
          {options.length > 8 ? (
            <TextInput value={q} onChangeText={setQ} placeholder="Ara" placeholderTextColor="#8A8F98" style={s.search} autoCapitalize="none" />
          ) : null}
          <FlatList
            data={list} keyExtractor={(o) => String(o.id)} keyboardShouldPersistTaps="handled"
            ListEmptyComponent={<Text style={s.empty}>Sonuç yok.</Text>}
            renderItem={({ item }) => {
              const on = String(item.id) === value;
              return (
                <Pressable accessibilityRole="button" onPress={() => { onChange(String(item.id)); setOpen(false); }} style={[s.row, on && { backgroundColor: "#EEF2FA" }]}>
                  <Text style={[s.rowTxt, on && { fontWeight: "800", color: t.navy }]}>{item.name}</Text>
                  {on ? <Text style={{ color: t.navy, fontWeight: "800" }}>✓</Text> : null}
                </Pressable>
              );
            }}
          />
        </SafeAreaView>
      </Modal>
    </View>
  );
}

const s = StyleSheet.create({
  fld: { marginBottom: 12 },
  label: { fontSize: 14, fontWeight: "600", marginBottom: 4 },
  box: { flexDirection: "row", alignItems: "center", borderWidth: 1, borderColor: "#C9CDD4", borderRadius: 10, paddingHorizontal: 12, paddingVertical: 13, backgroundColor: "#fff" },
  val: { flex: 1, fontSize: 16, color: "#111" },
  arrow: { fontSize: 14, color: "#6B7280", marginLeft: 8 },
  head: { flexDirection: "row", alignItems: "center", justifyContent: "space-between", padding: 16, borderBottomWidth: 2 },
  title: { fontSize: 18, fontWeight: "800" },
  close: { fontSize: 16, fontWeight: "700", color: "#374151", padding: 6 },
  search: { margin: 12, borderWidth: 1, borderColor: "#C9CDD4", borderRadius: 10, paddingHorizontal: 12, paddingVertical: 10, fontSize: 16, color: "#111" },
  row: { flexDirection: "row", justifyContent: "space-between", alignItems: "center", paddingHorizontal: 16, paddingVertical: 14, borderBottomWidth: 1, borderBottomColor: "#F0F1F4" },
  rowTxt: { fontSize: 16, color: "#111", flex: 1 },
  empty: { textAlign: "center", color: "#6B7280", marginTop: 30 },
});
