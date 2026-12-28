import { Stack, useLocalSearchParams } from "expo-router";
import { useCallback, useEffect, useRef, useState } from "react";
import { FlatList, StyleSheet, Text, View } from "react-native";
import { ListingCard, fromListing, type CardData } from "@/components/ListingCard";
import SearchBox from "@/components/SearchBox";
import { Loading } from "@/components/ui";
import { searchByText } from "@/lib/api";

// Arama sonuçları: yazıyı sunucu arar (başlık, marka, model, il, ilan kodu); aşağı kaydırdıkça sonraki sayfa gelir.
export default function Search() {
  const { q: qParam } = useLocalSearchParams<{ q?: string }>();
  const [q, setQ] = useState((qParam ?? "").toString());
  const [rows, setRows] = useState<CardData[] | null>(null);
  const [hasNext, setHasNext] = useState(false);
  const [failed, setFailed] = useState(false);
  const page = useRef(1);
  const busy = useRef(false);
  const stamp = useRef(0);

  const load = useCallback(async (reset: boolean) => {
    if (busy.current && !reset) return;
    busy.current = true;
    const my = ++stamp.current;
    if (reset) page.current = 1;
    try {
      const r = await searchByText(q, page.current);
      if (my === stamp.current) {
        const mapped = r.rows.map(fromListing);
        setRows((prev) => (reset || !prev ? mapped : [...prev, ...mapped.filter((m) => !prev.some((p) => p.id === m.id))]));
        setHasNext(r.hasNext); setFailed(false);
      }
    } catch { if (my === stamp.current) { setFailed(true); setRows([]); } }
    busy.current = false;
  }, [q]);

  useEffect(() => { setRows(null); if (q.trim().length >= 2) void load(true); else setRows([]); }, [q, load]);

  return (
    <>
      <Stack.Screen options={{ title: "Arama" }} />
      <FlatList
        data={rows ?? []}
        keyExtractor={(d) => d.id}
        renderItem={({ item }) => <ListingCard d={item} />}
        contentContainerStyle={{ padding: 14 }}
        keyboardShouldPersistTaps="handled"
        ListHeaderComponent={<View style={{ marginBottom: 12 }}><SearchBox initial={q} onSubmit={setQ} /></View>}
        ListEmptyComponent={rows === null ? <Loading /> : (
          <Text style={s.empty}>
            {failed ? "Arama şu an yapılamadı. Biraz sonra tekrar dene."
              : q.trim().length < 2 ? "En az 2 harf yaz."
              : `“${q.trim()}” için ilan bulunamadı. Marka, model, il ya da ilan kodu ile deneyebilirsin.`}
          </Text>
        )}
        onEndReachedThreshold={0.4}
        onEndReached={() => { if (hasNext && !busy.current) { page.current += 1; void load(false); } }}
      />
    </>
  );
}

const s = StyleSheet.create({ empty: { textAlign: "center", color: "#6B7280", marginTop: 40, lineHeight: 21, paddingHorizontal: 12 } });
