import { useState } from "react";
import { Pressable, StyleSheet, Text, View } from "react-native";
import Svg, { G, Path, Text as SvgText } from "react-native-svg";
import { DECOR, PART_IDS, PART_LABEL, PARTS, STATUS_COLOR, STATUS_IDS, STATUS_LABEL, VIEWBOX, WATERMARK, type PartId, type PartStatus } from "@/lib/paint";
import { useTheme } from "@/lib/theme";

export type PaintValue = Record<PartId, PartStatus>;
export const emptyParts = (): PaintValue => Object.fromEntries(PART_IDS.map((p) => [p, "original"])) as PaintValue;

// Boya ve değişen şeması (düzenlenebilir): parçaya dokunuldukça durum döner
// Orijinal → Lokal boyalı → Boyalı → Değişen → Orijinal. Altta elle seçme listesi de var.
export default function PaintEdit({ value, onChange }: { value: PaintValue; onChange: (v: PaintValue) => void }) {
  const t = useTheme();
  const [last, setLast] = useState<PartId | null>(null);
  const [list, setList] = useState(false);
  const cycle = (p: PartId) => {
    const nxt = STATUS_IDS[(STATUS_IDS.indexOf(value[p]) + 1) % STATUS_IDS.length];
    onChange({ ...value, [p]: nxt });
    setLast(p);
  };
  const marks: { x: number; y: number }[] = [];
  for (let y = 40; y < 520; y += 80) for (let x = -40; x < 260; x += 120) marks.push({ x: x + ((y / 80) % 2) * 60, y });
  return (
    <View>
      <View style={s.fig}>
        <Svg width={200} height={417} viewBox={VIEWBOX} accessibilityLabel="Araç boya ve değişen şeması">
          {DECOR.map((d, i) => <Path key={i} d={d.d} fill={d.fill} stroke="#4a4a4a" strokeWidth={1} />)}
          <G stroke="#4a4a4a" strokeWidth={2} strokeLinejoin="round">
            {PART_IDS.map((p) => (
              <Path key={p} d={PARTS[p]} fill={STATUS_COLOR[value[p]]} onPress={() => cycle(p)} />
            ))}
          </G>
          <G rotation={-28} origin="120, 250" pointerEvents="none">
            {marks.map((m, i) => (
              <SvgText key={i} x={m.x} y={m.y} fontSize={11} fontWeight="700" fill="#14295A" fillOpacity={0.14}>{WATERMARK}</SvgText>
            ))}
          </G>
        </Svg>
      </View>
      <View style={s.legend}>
        {STATUS_IDS.map((k) => (
          <View key={k} style={s.lg}><View style={[s.dot, { backgroundColor: STATUS_COLOR[k] }]} /><Text style={s.lt}>{STATUS_LABEL[k]}</Text></View>
        ))}
      </View>
      <Text style={s.hint}>
        {last ? `${PART_LABEL[last]}: ${STATUS_LABEL[value[last]]}` : "Çizimde bir parçaya dokun. Her dokunuşta durum değişir."}
      </Text>
      <Text style={s.small}>Orijinal → Lokal boyalı → Boyalı → Değişen → Orijinal. Dokunmadığın parça orijinal sayılır.</Text>
      <Pressable accessibilityRole="button" onPress={() => setList((o) => !o)} style={s.toggle}>
        <Text style={[s.toggleTxt, { color: t.navy }]}>Elle seç (liste) {list ? "▴" : "▾"}</Text>
      </Pressable>
      {list ? PART_IDS.map((p) => (
        <Pressable key={p} accessibilityRole="button" onPress={() => cycle(p)} style={s.row}>
          <Text style={s.rowName}>{PART_LABEL[p]}</Text>
          <View style={[s.pill, { backgroundColor: STATUS_COLOR[value[p]] }]}><Text style={s.pillTxt}>{STATUS_LABEL[value[p]]}</Text></View>
        </Pressable>
      )) : null}
      <Pressable accessibilityRole="button" onPress={() => { onChange(emptyParts()); setLast(null); }} style={s.toggle}>
        <Text style={[s.toggleTxt, { color: t.navy }]}>Hepsini orijinal yap</Text>
      </Pressable>
    </View>
  );
}

const s = StyleSheet.create({
  fig: { alignItems: "center", marginBottom: 8 },
  legend: { flexDirection: "row", flexWrap: "wrap", justifyContent: "center", gap: 12, marginBottom: 8 },
  lg: { flexDirection: "row", alignItems: "center" },
  dot: { width: 12, height: 12, borderRadius: 3, marginRight: 5, borderWidth: 1, borderColor: "#4a4a4a" },
  lt: { fontSize: 12, color: "#374151" },
  hint: { fontSize: 15, fontWeight: "700", textAlign: "center", color: "#111", marginBottom: 4 },
  small: { fontSize: 12, color: "#6B7280", textAlign: "center", marginBottom: 6 },
  toggle: { paddingVertical: 10, alignItems: "center" },
  toggleTxt: { fontSize: 15, fontWeight: "700" },
  row: { flexDirection: "row", alignItems: "center", justifyContent: "space-between", paddingVertical: 10, borderBottomWidth: 1, borderBottomColor: "#F0F1F4" },
  rowName: { fontSize: 15, color: "#111" },
  pill: { borderRadius: 14, paddingHorizontal: 12, paddingVertical: 5 },
  pillTxt: { fontSize: 13, fontWeight: "700", color: "#111" },
});
