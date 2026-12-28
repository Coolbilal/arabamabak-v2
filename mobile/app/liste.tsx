import { Stack, useLocalSearchParams } from "expo-router";
import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import { FlatList, Pressable, RefreshControl, StyleSheet, Text, View } from "react-native";
import { ListingCard, fromAuction, fromListing, type CardData } from "@/components/ListingCard";
import { EMPTY_FILTERS, FilterPanel, activeCount, defaultSort, toNum, type Filters, type ListMode } from "@/components/ListFilters";
import { Empty, Loading } from "@/components/ui";
import { auctionIdsOfType, getAuctionRows, searchFiltered, type ListSort } from "@/lib/api";
import { syncClock } from "@/lib/clock";
import { configured } from "@/lib/supabase";
import { useTheme } from "@/lib/theme";
import type { AuctionRow } from "@/lib/types";

// İlan listesi (üç tür): açık artırması devam edenler, açık artırması yaklaşanlar, ücretsiz ilanlar.
// Ücretsiz ilanda süzgeç sunucuda, açık artırmalarda ekranda uygulanır (liste kısa ve 10 sn'de bir tazelenir).
const TITLES: Record<ListMode, string> = { live: "Açık artırması devam edenler", upcoming: "Açık artırması yaklaşanlar", free: "Ücretsiz ilanlar" };
const EMPTY: Record<ListMode, string> = {
  live: "Şu an canlı açık artırma yok.", upcoming: "Yaklaşan açık artırma yok.", free: "Ücretsiz ilan bulunamadı.",
};

const price = (r: AuctionRow) => Number((r.status === "live" ? r.current_price : r.opening_price ?? r.current_price) ?? 0);

function applyAuctionFilters(rows: AuctionRow[], f: Filters, typeIds: Set<string> | null): AuctionRow[] {
  const yMin = toNum(f.yearMin), yMax = toNum(f.yearMax), kmMax = toNum(f.kmMax), pMin = toNum(f.priceMin), pMax = toNum(f.priceMax);
  const out = rows.filter((r) => {
    if (typeIds && !typeIds.has(r.listing_id)) return false;
    if (f.cityName && r.city !== f.cityName) return false;
    if (f.brandName && r.brand !== f.brandName) return false;
    if (f.modelName && r.model !== f.modelName) return false;
    if (yMin !== undefined && (r.model_year ?? 0) < yMin) return false;
    if (yMax !== undefined && (r.model_year ?? 9999) > yMax) return false;
    if (kmMax !== undefined && (r.km ?? 0) > kmMax) return false;
    const p = price(r);
    if (pMin !== undefined && p < pMin) return false;
    if (pMax !== undefined && p > pMax) return false;
    return true;
  });
  if (f.sort === "price_asc") out.sort((a, b) => price(a) - price(b));
  else if (f.sort === "price_desc") out.sort((a, b) => price(b) - price(a));
  return out; // "time": sunucu zaten başlangıç saatine göre sıralı verir
}

export default function ListScreen() {
  const t = useTheme();
  const { type } = useLocalSearchParams<{ type?: string }>();
  const mode: ListMode = type === "live" || type === "upcoming" ? type : "free";
  const [filters, setFilters] = useState<Filters>({ ...EMPTY_FILTERS, sort: defaultSort(mode) });
  const [open, setOpen] = useState(false);
  const [refreshing, setRefreshing] = useState(false);

  // --- Ücretsiz ilanlar (sunucu süzer, sayfalı) ---
  const [freeRows, setFreeRows] = useState<CardData[] | null>(null);
  const [hasNext, setHasNext] = useState(false);
  const page = useRef(1);
  const busy = useRef(false);
  const stamp = useRef(0);

  const loadFree = useCallback(async (reset: boolean) => {
    if (busy.current && !reset) return;
    busy.current = true;
    const my = ++stamp.current;
    if (reset) page.current = 1;
    const r = await searchFiltered({
      kind: "free", vehicleType: filters.vt || undefined,
      cityId: toNum(filters.city), brandId: toNum(filters.brand), modelId: toNum(filters.model),
      yearMin: toNum(filters.yearMin), yearMax: toNum(filters.yearMax), kmMax: toNum(filters.kmMax),
      priceMin: toNum(filters.priceMin), priceMax: toNum(filters.priceMax), sort: (filters.sort || "newest") as ListSort,
    }, page.current);
    if (my === stamp.current) {
      const mapped = r.rows.map(fromListing);
      setFreeRows((prev) => (reset || !prev ? mapped : [...prev, ...mapped.filter((m) => !prev.some((p) => p.id === m.id))]));
      setHasNext(r.hasNext);
    }
    busy.current = false;
  }, [filters]);

  // --- Açık artırmalar (liste çekilir, ekranda süzülür) ---
  const [auctionRows, setAuctionRows] = useState<AuctionRow[] | null>(null);
  const [typeIds, setTypeIds] = useState<Set<string> | null>(null);

  const loadAuctions = useCallback(async () => {
    void syncClock();
    setAuctionRows(await getAuctionRows());
  }, []);

  useEffect(() => {
    if (!configured) return;
    if (mode === "free") { setFreeRows(null); void loadFree(true); return; }
    void loadAuctions();
    const id = setInterval(() => { void loadAuctions(); }, 10000);
    return () => clearInterval(id);
  }, [mode, loadFree, loadAuctions]);

  // Araç sınıfı seçiliyse o sınıftaki açık artırma ilanlarının kimlikleri
  useEffect(() => {
    if (mode === "free" || !filters.vt) { setTypeIds(null); return; }
    let live = true;
    void auctionIdsOfType(filters.vt).then((s) => { if (live) setTypeIds(s); });
    return () => { live = false; };
  }, [mode, filters.vt]);

  const auctionCards = useMemo<CardData[] | null>(() => {
    if (mode === "free" || !auctionRows) return null;
    if (filters.vt && !typeIds) return null; // sınıf kimlikleri gelene kadar bekle
    const want = mode === "live" ? "live" : "scheduled";
    return applyAuctionFilters(auctionRows.filter((r) => r.status === want), filters, filters.vt ? typeIds : null).map(fromAuction);
  }, [mode, auctionRows, filters, typeIds]);

  if (!configured) return <Empty>Uygulama ayarı eksik (.env).</Empty>;

  const rows = mode === "free" ? freeRows : auctionCards;
  const n = activeCount(filters);
  const refresh = async () => { setRefreshing(true); if (mode === "free") await loadFree(true); else await loadAuctions(); setRefreshing(false); };

  return (
    <>
      <Stack.Screen options={{ title: TITLES[mode] }} />
      <FlatList
        data={rows ?? []}
        keyExtractor={(d) => d.id}
        renderItem={({ item }) => <ListingCard d={item} />}
        contentContainerStyle={{ padding: 14 }}
        keyboardShouldPersistTaps="handled"
        ListHeaderComponent={
          <View>
            <Pressable accessibilityRole="button" onPress={() => setOpen((o) => !o)} style={[s.fbtn, { borderColor: t.navy }]}>
              <Text style={[s.fbtnTxt, { color: t.navy }]}>
                Filtrele{n ? ` (${n})` : ""} {open ? "▴" : "▾"}
              </Text>
            </Pressable>
            {open ? <FilterPanel mode={mode} applied={filters} onApply={setFilters} onClose={() => setOpen(false)} /> : null}
            {rows && rows.length ? <Text style={s.count}>{rows.length}{mode === "free" && hasNext ? "+" : ""} ilan</Text> : null}
          </View>
        }
        ListEmptyComponent={rows === null ? <Loading /> : <Text style={s.empty}>{n ? "Bu süzgeçle ilan bulunamadı." : EMPTY[mode]}</Text>}
        onEndReachedThreshold={0.4}
        onEndReached={() => {
          if (mode === "free" && hasNext && !busy.current) { page.current += 1; void loadFree(false); }
        }}
        refreshControl={<RefreshControl refreshing={refreshing} onRefresh={refresh} />}
      />
    </>
  );
}

const s = StyleSheet.create({
  fbtn: { borderWidth: 1.5, borderRadius: 12, paddingVertical: 12, alignItems: "center", backgroundColor: "#fff", marginBottom: 12 },
  fbtnTxt: { fontSize: 16, fontWeight: "800" },
  count: { color: "#6B7280", fontSize: 13, marginBottom: 8 },
  empty: { textAlign: "center", color: "#6B7280", marginTop: 40 },
});
