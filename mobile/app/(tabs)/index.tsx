import { router } from "expo-router";
import { useCallback, useEffect, useState } from "react";
import { Pressable, RefreshControl, ScrollView, StyleSheet, Text, View } from "react-native";
import { ListingCard, fromAuction, fromListing, type CardData } from "@/components/ListingCard";
import SearchBox from "@/components/SearchBox";
import { Empty, Loading } from "@/components/ui";
import { syncClock } from "@/lib/clock";
import { configured } from "@/lib/supabase";
import { useTheme } from "@/lib/theme";
import { getAuctions, getFreeListings, getPremium } from "@/lib/api";

type Data = { live: CardData[]; upcoming: CardData[]; premium: CardData[]; free: CardData[] };

const SHOW = 5; // her bölümde en çok kaç ilan; devamı "Tümünü gör" ile

function Section({ title, items, to }: { title: string; items: CardData[]; to?: "live" | "upcoming" | "free" }) {
  const t = useTheme();
  if (!items.length) return null;
  return (
    <View style={{ marginBottom: 6 }}>
      <View style={s.secHead}>
        <Text style={[s.secTitle, { color: t.navy }]}>{title}</Text>
        {to ? (
          <Text accessibilityRole="link" style={[s.more, { color: t.navy }]} onPress={() => router.push({ pathname: "/liste", params: { type: to } })}>Tümünü gör ›</Text>
        ) : null}
      </View>
      {items.slice(0, SHOW).map((d) => <ListingCard key={d.id} d={d} />)}
    </View>
  );
}

// Anasayfa: arama, İlanlar ve Ekspertiz düğmeleri; altında vitrin, canlı ve yaklaşan açık artırmalar, ücretsiz ilanlar.
// Veri aşağı çekince ve 10 saniyede bir tazelenir.
export default function Home() {
  const t = useTheme();
  const [data, setData] = useState<Data | null>(null);
  const [refreshing, setRefreshing] = useState(false);

  const load = useCallback(async () => {
    void syncClock();
    const [a, p, f] = await Promise.all([getAuctions(), getPremium(SHOW), getFreeListings(SHOW)]);
    setData({ live: a.live.map(fromAuction), upcoming: a.upcoming.map(fromAuction), premium: p.map(fromListing), free: f.map(fromListing) });
  }, []);

  useEffect(() => {
    if (!configured) return;
    void load();
    const id = setInterval(() => { void load(); }, 10000);
    return () => clearInterval(id);
  }, [load]);

  if (!configured) return <Empty>Uygulama ayarı eksik: .env dosyasında EXPO_PUBLIC_SUPABASE_URL ve EXPO_PUBLIC_SUPABASE_PUBLISHABLE_KEY tanımlı olmalı.</Empty>;

  const none = !!data && !data.live.length && !data.upcoming.length && !data.premium.length && !data.free.length;
  return (
    <ScrollView
      contentContainerStyle={{ padding: 14 }}
      keyboardShouldPersistTaps="handled"
      refreshControl={<RefreshControl refreshing={refreshing} onRefresh={async () => { setRefreshing(true); await load(); setRefreshing(false); }} />}
    >
      <SearchBox />
      <View style={s.btnRow}>
        <Pressable accessibilityRole="button" onPress={() => router.push("/ilanlar")} style={[s.big, { backgroundColor: t.table_head, borderWidth: 2, borderColor: "#C9D3E8" }]}>
          <Text style={s.bigIcon}>☰</Text>
          <Text style={[s.bigText, { color: t.navy }]}>İlanlar</Text>
        </Pressable>
        <Pressable accessibilityRole="button" onPress={() => router.push("/ekspertiz-cins")} style={[s.big, { backgroundColor: t.hero_bg, borderWidth: 2, borderColor: t.accent }]}>
          <Text style={s.bigIcon}>🔧</Text>
          <Text style={[s.bigText, { color: t.navy }]}>Ekspertiz yaptır</Text>
        </Pressable>
        <Pressable accessibilityRole="button" onPress={() => router.push("/ilan-ver")} style={[s.big, { backgroundColor: t.navy }]}>
          <Text style={s.bigIcon}>＋</Text>
          <Text style={[s.bigText, { color: "#fff" }]}>İlan ver</Text>
        </Pressable>
      </View>

      {!data ? <Loading /> : none ? (
        <Text style={{ textAlign: "center", color: "#6B7280", marginTop: 40 }}>Şu an gösterilecek ilan yok.</Text>
      ) : (
        <>
          <Section title="Premium vitrin" items={data.premium} />
          <Section title="Canlı açık artırmalar" items={data.live} to="live" />
          <Section title="Açık artırmaya çıkacaklar" items={data.upcoming} to="upcoming" />
          <Section title="Yeni ücretsiz ilanlar" items={data.free} to="free" />
        </>
      )}
    </ScrollView>
  );
}

const s = StyleSheet.create({
  btnRow: { flexDirection: "row", gap: 8, marginTop: 12, marginBottom: 6 },
  big: { flex: 1, borderRadius: 14, paddingVertical: 16, paddingHorizontal: 4, alignItems: "center", justifyContent: "center" },
  bigIcon: { fontSize: 22, marginBottom: 4 },
  bigText: { fontSize: 14, fontWeight: "800", textAlign: "center" },
  secHead: { flexDirection: "row", alignItems: "baseline", justifyContent: "space-between", marginTop: 14, marginBottom: 8 },
  secTitle: { fontSize: 19, fontWeight: "800" },
  more: { fontSize: 14, fontWeight: "700", padding: 4 },
});
