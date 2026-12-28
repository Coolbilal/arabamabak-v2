import { router, useFocusEffect, useLocalSearchParams } from "expo-router";
import { useCallback, useState } from "react";
import { ScrollView, StyleSheet, Text, View } from "react-native";
import { NeedLogin } from "@/components/NeedLogin";
import { Button, Card, ErrorText, Info, Loading } from "@/components/ui";
import { acceptAuctionOffer, declineAuctionOffer, getAuctionOffer, type AuctionOfferDetail } from "@/lib/api";
import { useAuth } from "@/lib/auth";
import { formatPrice } from "@/lib/format";
import { useTheme } from "@/lib/theme";

const REASON: Record<string, string> = {
  expired: "Bu teklifin süresi doldu.", accepted: "Bu teklifi kabul ettin; ilanın açık artırma onayına gönderildi.",
  declined: "Bu teklifi reddettin; ilanın ücretsiz olarak yayında kalır.", cancelled: "Bu teklif iptal edildi.",
  listing_closed: "İlan artık yayında olmadığı için açık artırmaya çıkarılamaz.",
  module_closed: "Açık artırma şu an kapalı. Daha sonra tekrar dene.", class_closed: "Bu araç sınıfı için açık artırma şu an kapalı.",
};

// Ücretsiz ilanın "açık artırmaya çıkar" oyları eşiği geçince gelen teklif. Karar ilan sahibinindir; kurallar sunucuda.
export default function OfferScreen() {
  const t = useTheme();
  const { session, loading } = useAuth();
  const { id } = useLocalSearchParams<{ id: string }>();
  const [d, setD] = useState<AuctionOfferDetail | null | undefined>(undefined);
  const [err, setErr] = useState("");
  const [done, setDone] = useState("");
  const [busy, setBusy] = useState(false);

  const load = useCallback(async () => {
    if (!id) { setD(null); return; }
    const r = await getAuctionOffer(String(id));
    if (r.error) setErr(r.error);
    setD(r.data);
  }, [id]);
  useFocusEffect(useCallback(() => { if (session) void load(); }, [session, load]));

  if (loading) return <Loading />;
  if (!session) return <NeedLogin text="Bu teklifi görmek için giriş yapmalısın." />;
  if (d === undefined) return <Loading />;
  if (!d) {
    return (
      <ScrollView contentContainerStyle={{ padding: 16 }}>
        {err ? <ErrorText>{err}</ErrorText> : <Info>Bu ilan için sana ait bir teklif bulunamadı.</Info>}
        <Button title="İlanlarıma git" kind="outline" onPress={() => router.replace("/ilanlarim")} />
      </ScrollView>
    );
  }

  async function act(accept: boolean) {
    setBusy(true); setErr("");
    const e = accept ? await acceptAuctionOffer(String(id)) : await declineAuctionOffer(String(id));
    setBusy(false);
    if (e) { setErr(e); return; }
    setDone(accept
      ? "İlanın açık artırmaya dönüştürüldü ve yönetici onayına gönderildi. Onaylanınca yayına girer."
      : "Teklif reddedildi. İlanın ücretsiz olarak yayında kalır.");
    await load();
  }

  const f = d.fees;
  const note = d.reason ? REASON[d.reason] ?? "Bu teklif şu an kabul edilemez." : "";
  return (
    <ScrollView contentContainerStyle={{ padding: 16 }}>
      <Text style={[s.h, { color: t.navy }]}>İlanın açık artırmaya çıkmak için oy topladı</Text>
      <Text style={s.p}>
        <Text style={s.b}>{d.listing.title || "İlanın"}</Text>{d.listing.public_code ? ` · ${d.listing.public_code}` : ""} {d.offer.votes} oy aldı. Dilersen ilanını açık artırmaya çıkarabilirsin; karar senindir.
      </Text>
      <Card>
        <Row k="İlan fiyatı (açılış fiyatı)" v={d.listing.price ? formatPrice(d.listing.price) : "-"} />
        <Row k="Açık artırma ilan ücreti" v={f.use_package_right ? "Paket hakkından düşer (ücret yok)" : formatPrice(f.listing_fee)} />
        <Row k="Kazanan alıcıdan modül ücreti" v={formatPrice(f.module_fee)} />
        <Row k="Teklifin son günü" v={new Date(d.offer.expires_at).toLocaleString("tr-TR", { timeZone: "Europe/Istanbul" })} />
      </Card>
      <Text style={s.small}>
        Açık artırmaya çıkarırsan ilanın yeniden yönetici onayına gider; onaylanınca slot atanır. Ücretsiz ilan hakkın kullanılmış sayılmaya devam eder. Yönetici reddederse ilanın ücretsiz olarak geri döner ve ücret iade edilir.
      </Text>
      {done ? <Info>{done}</Info> : null}
      {err ? <ErrorText>{err}</ErrorText> : null}
      {!done && note ? <Info>{note}</Info> : null}
      {!done && d.can_accept ? (
        <View>
          <Button title="Açık artırmaya çıkar" busy={busy} onPress={() => { void act(true); }} />
          <Button title="Şimdilik istemiyorum" kind="outline" disabled={busy} onPress={() => { void act(false); }} />
        </View>
      ) : null}
      <Button title="İlanlarıma git" kind="outline" onPress={() => router.replace("/ilanlarim")} />
    </ScrollView>
  );
}

function Row({ k, v }: { k: string; v: string }) {
  return (
    <View style={s.row}>
      <Text style={s.k}>{k}</Text>
      <Text style={s.v}>{v}</Text>
    </View>
  );
}

const s = StyleSheet.create({
  h: { fontSize: 20, fontWeight: "800", marginBottom: 8 },
  p: { fontSize: 15, color: "#374151", marginBottom: 12, lineHeight: 21 },
  b: { fontWeight: "800", color: "#111" },
  small: { fontSize: 12, color: "#6B7280", marginBottom: 12, lineHeight: 17 },
  row: { marginBottom: 8 },
  k: { fontSize: 13, color: "#6B7280" },
  v: { fontSize: 16, fontWeight: "700", color: "#111" },
});
