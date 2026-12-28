import { router, useFocusEffect } from "expo-router";
import { useCallback, useState } from "react";
import { Alert, Pressable, ScrollView, StyleSheet, Text, View } from "react-native";
import { NeedLogin } from "@/components/NeedLogin";
import { Button, Card, ErrorText, Info, Loading } from "@/components/ui";
import {
  getListingQuota, getMyAuctionOffers, getMyListings, getPublicSettings, makeListingPremium, removeMyListing,
  type AuctionOfferRow, type ListingQuota, type MyListingRow,
} from "@/lib/api";
import { useAuth } from "@/lib/auth";
import { formatPrice } from "@/lib/format";
import { useTheme } from "@/lib/theme";

const STATUS: Record<string, string> = {
  draft: "Taslak", pending_approval: "Onay bekliyor", live: "Yayında", rejected: "Reddedildi",
  removed: "Kaldırıldı", passive: "Pasif", expired: "Süresi doldu", sold: "Satıldı",
};
const STATUS_BG: Record<string, [string, string]> = {
  live: ["#ECFDF3", "#054F31"], pending_approval: ["#FFFAEB", "#7A4B00"], rejected: ["#FEF3F2", "#B42318"], draft: ["#F3F4F6", "#374151"],
};
const day = (v: string) => new Date(v).toLocaleDateString("tr-TR", { timeZone: "Europe/Istanbul" });

// İlanlarım: taslakları sürdür / sil, yayındakini kaldır, premium yap, açık artırmaya çıkar teklifini gör. Tüm kurallar sunucuda.
export default function MyListings() {
  const t = useTheme();
  const { session, loading } = useAuth();
  const [rows, setRows] = useState<MyListingRow[] | null>(null);
  const [quota, setQuota] = useState<ListingQuota | null>(null);
  const [offers, setOffers] = useState<AuctionOfferRow[]>([]);
  const [msg, setMsg] = useState<{ ok: boolean; text: string } | null>(null);
  const [busy, setBusy] = useState("");

  const load = useCallback(async () => {
    const [l, q, o] = await Promise.all([getMyListings(), getListingQuota(), getMyAuctionOffers()]);
    setRows(l); setQuota(q); setOffers(o);
  }, []);
  useFocusEffect(useCallback(() => { if (session) void load(); }, [session, load]));

  if (loading) return <Loading />;
  if (!session) return <NeedLogin text="İlanlarını görmek için giriş yap." />;

  function open(x: MyListingRow) {
    if (x.status === "draft") router.push({ pathname: "/ilan-ver", params: { id: x.id } });
    else router.push(`/ilan/${x.id}`);
  }

  async function doRemove(x: MyListingRow) {
    setBusy(x.id); setMsg(null);
    const e = await removeMyListing(x.id);
    setBusy("");
    if (e) { setMsg({ ok: false, text: e }); return; }
    setMsg({ ok: true, text: x.status === "draft" ? "Taslak silindi." : "İlan kaldırıldı." });
    await load();
  }
  function askRemove(x: MyListingRow) {
    const draft = x.status === "draft";
    Alert.alert(
      draft ? "Taslağı sil" : "İlanı kaldır",
      draft ? "Bu taslak silinecek. Geri alınamaz." : "Bu ilanı kaldırmak istediğine emin misin? Kaldırılan ilanın hakkı geri gelmez.",
      [{ text: "Vazgeç", style: "cancel" }, { text: draft ? "Sil" : "Kaldır", style: "destructive", onPress: () => { void doRemove(x); } }],
    );
  }

  async function doPremium(x: MyListingRow) {
    setBusy(x.id); setMsg(null);
    const e = await makeListingPremium(x.id);
    setBusy("");
    if (e) { setMsg({ ok: false, text: e }); return; }
    setMsg({ ok: true, text: "İlanın premium yapıldı." });
    await load();
  }
  async function askPremium(x: MyListingRow) {
    const st = await getPublicSettings();
    const days = Number(st?.["premium.duration_days"] ?? 0);
    const fee = Number(st?.["premium.fee"] ?? 0);
    const text = `İlanın premium yapılacak${days > 0 ? ` (${days} gün)` : ""}; vitrinde ve listede üstte görünür.${fee > 0 ? ` ${formatPrice(fee)} bakiyenden düşer.` : ""}`;
    Alert.alert("Premium yap", text, [{ text: "Vazgeç", style: "cancel" }, { text: "Premium yap", onPress: () => { void doPremium(x); } }]);
  }

  const canRemove = (x: MyListingRow) => ["draft", "pending_approval", "live"].includes(x.status) && !(x.kind === "auction" && x.status !== "draft");

  return (
    <ScrollView contentContainerStyle={{ padding: 16 }}>
      <Button title="Yeni ilan ver" onPress={() => router.push("/ilan-ver")} />
      <View style={{ height: 12 }} />
      {quota ? (
        <Info>Ücretsiz ilan hakkın: son 12 ayda {quota.year_used}/{quota.year_limit} kullandın, kalan {quota.year_remaining}. Aynı anda yayında en çok {quota.max_live} ücretsiz ilan olabilir.</Info>
      ) : null}
      {offers.map((o) => (
        <Card key={o.listing_id}>
          <Text style={s.p}><Text style={s.b}>{o.title || "İlanın"}</Text> açık artırmaya çıkmak için <Text style={s.b}>{o.votes}</Text> oy aldı. Son gün: {day(o.expires_at)}.</Text>
          <Button title="Teklifi gör ve karar ver" kind="outline" onPress={() => router.push({ pathname: "/acik-artirmaya-cik", params: { id: o.listing_id } })} />
        </Card>
      ))}
      {msg ? (msg.ok ? <Info>{msg.text}</Info> : <ErrorText>{msg.text}</ErrorText>) : null}

      {rows === null ? <Loading /> : rows.length === 0 ? (
        <Card><Text style={s.p}>Henüz ilanın yok.</Text></Card>
      ) : rows.map((x) => {
        const [bg, fg] = STATUS_BG[x.status] ?? ["#F3F4F6", "#374151"];
        return (
          <Card key={x.id}>
            <Pressable accessibilityRole="link" onPress={() => open(x)}>
              <Text style={[s.title, { color: t.navy }]}>{x.title || "Başlıksız taslak"}</Text>
            </Pressable>
            <View style={s.meta}>
              <Text style={[s.badge, { backgroundColor: bg, color: fg }]}>{STATUS[x.status] ?? x.status}</Text>
              <Text style={s.small}>{x.kind === "auction" ? "Açık artırma" : "Ücretsiz ilan"}</Text>
              <Text style={s.small}>ILN no: {x.listing_no}</Text>
            </View>
            <Text style={s.small}>
              {x.published_at ? `Yayın: ${day(x.published_at)}` : `Oluşturma: ${day(x.created_at)}`}
              {x.expires_at && x.status === "live" ? `  ·  Bitiş: ${day(x.expires_at)}` : ""}
            </Text>
            {x.status === "rejected" && x.decision_note ? <Text style={s.note}>Red nedeni: {x.decision_note}</Text> : null}
            <Text style={[s.price, { color: t.navy }]}>{x.price ? formatPrice(x.price) : "-"}</Text>
            <Button title={x.status === "draft" ? "Devam et" : "Görüntüle"} kind="outline" onPress={() => open(x)} />
            {x.status === "live" && x.kind === "free" ? (
              <Button title="Premium yap" busy={busy === x.id} onPress={() => { void askPremium(x); }} />
            ) : null}
            {canRemove(x) ? (
              <Button title={x.status === "draft" ? "Sil" : "Kaldır"} kind="outline" busy={busy === x.id} onPress={() => askRemove(x)} />
            ) : null}
          </Card>
        );
      })}
    </ScrollView>
  );
}

const s = StyleSheet.create({
  p: { fontSize: 14, color: "#374151", marginBottom: 6, lineHeight: 20 },
  b: { fontWeight: "800", color: "#111" },
  title: { fontSize: 17, fontWeight: "800", marginBottom: 6 },
  meta: { flexDirection: "row", flexWrap: "wrap", alignItems: "center", gap: 8, marginBottom: 6 },
  badge: { fontSize: 12, fontWeight: "800", paddingHorizontal: 8, paddingVertical: 3, borderRadius: 8, overflow: "hidden" },
  small: { fontSize: 13, color: "#6B7280" },
  note: { fontSize: 13, color: "#B42318", marginTop: 6 },
  price: { fontSize: 20, fontWeight: "800", marginVertical: 8 },
});
