import { router } from "expo-router";
import { useState } from "react";
import { Pressable, StyleSheet, Text, TextInput, View } from "react-native";
import { useTheme } from "@/lib/theme";

// Arama kutusu: yazıp "Ara"ya basınca sonuçlar /ara ekranında açılır (marka, model, il, ilan kodu...).
export default function SearchBox({ initial = "", autoFocus = false, onSubmit }: { initial?: string; autoFocus?: boolean; onSubmit?: (q: string) => void }) {
  const t = useTheme();
  const [q, setQ] = useState(initial);
  const go = () => {
    const v = q.trim();
    if (v.length < 2) return;
    if (onSubmit) onSubmit(v); else router.push({ pathname: "/ara", params: { q: v } });
  };
  return (
    <View style={[s.box, { borderColor: t.navy }]}>
      <TextInput
        value={q} onChangeText={setQ} onSubmitEditing={go} autoFocus={autoFocus} returnKeyType="search"
        placeholder="Marka, model, il veya ilan kodu ara" placeholderTextColor="#8A8F98" style={s.input} autoCapitalize="none"
        accessibilityLabel="Ara"
      />
      <Pressable accessibilityRole="button" accessibilityLabel="Ara" onPress={go} style={[s.btn, { backgroundColor: t.accent }]}>
        <Text style={s.btnText}>Ara</Text>
      </Pressable>
    </View>
  );
}

const s = StyleSheet.create({
  box: { flexDirection: "row", alignItems: "center", borderWidth: 2, borderRadius: 12, backgroundColor: "#fff", overflow: "hidden" },
  input: { flex: 1, paddingHorizontal: 14, paddingVertical: 12, fontSize: 16, color: "#111" },
  btn: { paddingHorizontal: 18, alignSelf: "stretch", alignItems: "center", justifyContent: "center" },
  btnText: { fontWeight: "800", fontSize: 15, color: "#111" },
});
