import type { ReactNode } from "react";
import { Pressable, StyleSheet, Text, View } from "react-native";
import { Button } from "@/components/ui";
import { useTheme } from "@/lib/theme";

// İlan formunun ortak küçük parçaları
export function Nav({ back, onNext, busy, label = "Devam", disabled }: { back?: () => void; onNext: () => void; busy?: boolean; label?: string; disabled?: boolean }) {
  return (
    <View style={s.nav}>
      {back ? <View style={{ flex: 1 }}><Button title="Geri" kind="outline" onPress={back} /></View> : null}
      <View style={{ flex: back ? 2 : 1 }}><Button title={busy ? "Kaydediliyor…" : label} onPress={onNext} busy={busy} disabled={disabled} /></View>
    </View>
  );
}

export function Check({ on, onPress, children }: { on: boolean; onPress: () => void; children: ReactNode }) {
  return (
    <Pressable accessibilityRole="checkbox" accessibilityState={{ checked: on }} onPress={onPress} style={s.chk}>
      <Text style={s.box}>{on ? "☑" : "☐"}</Text>
      <Text style={s.chkTxt}>{children}</Text>
    </Pressable>
  );
}

export function Radio({ on, title, sub, onPress, disabled }: { on: boolean; title: string; sub?: string; onPress: () => void; disabled?: boolean }) {
  const t = useTheme();
  return (
    <Pressable accessibilityRole="radio" accessibilityState={{ selected: on, disabled }} disabled={disabled} onPress={onPress}
      style={[s.opt, on ? { borderColor: t.navy, backgroundColor: "#EEF2FA" } : null, disabled && { opacity: 0.5 }]}>
      <Text style={[s.dot, { color: t.navy }]}>{on ? "◉" : "○"}</Text>
      <View style={{ flex: 1 }}>
        <Text style={s.optTitle}>{title}</Text>
        {sub ? <Text style={s.optSub}>{sub}</Text> : null}
      </View>
    </Pressable>
  );
}

export const H2 = ({ children }: { children: ReactNode }) => {
  const t = useTheme();
  return <Text style={[s.h2, { color: t.navy }]}>{children}</Text>;
};
export const Sub = ({ children }: { children: ReactNode }) => <Text style={s.sub}>{children}</Text>;
export const digits = (x: string, max: number) => x.replace(/\D/g, "").slice(0, max);

const s = StyleSheet.create({
  nav: { flexDirection: "row", gap: 10, marginTop: 14, alignItems: "flex-end" },
  chk: { flexDirection: "row", alignItems: "flex-start", paddingVertical: 8 },
  box: { fontSize: 22, marginRight: 10, color: "#14295A" },
  chkTxt: { flex: 1, fontSize: 15, color: "#111", paddingTop: 2 },
  opt: { flexDirection: "row", alignItems: "center", borderWidth: 1.5, borderColor: "#C9CDD4", borderRadius: 12, padding: 12, marginBottom: 8, backgroundColor: "#fff" },
  dot: { fontSize: 20, marginRight: 10 },
  optTitle: { fontSize: 16, fontWeight: "700", color: "#111" },
  optSub: { fontSize: 13, color: "#6B7280", marginTop: 2 },
  h2: { fontSize: 20, fontWeight: "800", marginBottom: 6 },
  sub: { fontSize: 14, color: "#6B7280", marginBottom: 12 },
});
