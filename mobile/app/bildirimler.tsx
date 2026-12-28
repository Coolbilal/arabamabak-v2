import { router, useFocusEffect } from "expo-router";
import { useCallback, useState } from "react";
import { Pressable, ScrollView, StyleSheet, Switch, Text, View } from "react-native";
import { NeedLogin } from "@/components/NeedLogin";
import { Button, Card, Loading } from "@/components/ui";
import { getNotifications, getNotifyPrefs, markNotificationsRead, setNotifyPrefs, type NotificationRow, type NotifyPrefs } from "@/lib/api";
import { useAuth } from "@/lib/auth";
import { useTheme } from "@/lib/theme";

const dt = (v: string) => new Date(v).toLocaleString("tr-TR", { timeZone: "Europe/Istanbul", day: "2-digit", month: "2-digit", year: "numeric", hour: "2-digit", minute: "2-digit" });

type Target = { pathname: string; params?: Record<string, string> } | null;

// Bildirimdeki web adresini uygulamadaki ekrana çevirir. Uygulamada karşılığı olmayan adreslerde bildirim yalnızca okunur.
function target(link: string | null): Target {
  if (!link) return null;
  let m = link.match(/^\/ilan\/([0-9a-f-]{36})\/acik-artirmaya-cik$/i);
  if (m) return { pathname: "/acik-artirmaya-cik", params: { id: m[1] } };
  m = link.match(/^\/(?:ilan|acik-artirma)\/([0-9a-f-]{36})$/i);
  if (m) return { pathname: "/ilan/[id]", params: { id: m[1] } };
  if (link === "/hesabim/hesabi-sil") return { pathname: "/hesabi-sil" };
  return null;
}

// E-posta ve SMS tercihleri: kuyruk kapalıyken ya da işlev yokken hiçbir şey görünmez.
function PrefsBox() {
  const t = useTheme();
  const [p, setP] = useState<NotifyPrefs | null>(null);
  const [msg, setMsg] = useState("");
  const [busy, setBusy] = useState(false);
  useFocusEffect(useCallback(() => { void getNotifyPrefs().then(setP); }, []));
  if (!p || !p.outbox_on) return null;
  async function save(email: boolean, sms: boolean) {
    setBusy(true); setMsg("");
    const e = await setNotifyPrefs(email, sms);
    setBusy(false);
    if (e) { setMsg("Kaydedilemedi. Biraz sonra tekrar dene."); return; }
    setP((x) => (x ? { ...x, email_enabled: email, sms_enabled: sms } : x));
    setMsg("Tercihin kaydedildi.");
  }
  return (
    <Card>
      <Text style={[s.h, { color: t.navy }]}>Bildirim tercihlerim</Text>
      <Text style={s.p}>Bildirimlerin burada her zaman görünür. Ayrıca e-posta ya da SMS ile de haber almak isteyip istemediğini seç. Para iadesi gibi zorunlu bildirimler tercihine bakılmadan gönderilir.</Text>
      <View style={s.sw}>
        <Text style={s.swt}>E-posta ile haber ver{p.email ? ` (${p.email})` : ""}</Text>
        <Switch value={p.email_enabled} disabled={busy} onValueChange={(v) => { void save(v, p.sms_enabled); }} />
      </View>
      <View style={s.sw}>
        <Text style={s.swt}>SMS ile haber ver{p.phone ? ` (${p.phone})` : ""}</Text>
        <Switch value={p.sms_enabled} disabled={busy} onValueChange={(v) => { void save(p.email_enabled, v); }} />
      </View>
      {p.sms_enabled && !p.phone_verified ? <Text style={s.small}>SMS yalnızca doğrulanmış telefon numarasına gönderilir. Telefonun henüz doğrulanmadığı için şimdilik SMS gelmez.</Text> : null}
      {msg ? <Text style={s.small}>{msg}</Text> : null}
    </Card>
  );
}

export default function Notifications() {
  const t = useTheme();
  const { session, loading } = useAuth();
  const [rows, setRows] = useState<NotificationRow[] | null>(null);

  const load = useCallback(async () => { setRows(await getNotifications(50)); }, []);
  useFocusEffect(useCallback(() => { if (session) void load(); }, [session, load]));

  if (loading) return <Loading />;
  if (!session) return <NeedLogin text="Bildirimlerini görmek için giriş yap." />;

  async function read(ids: number[] | null) {
    await markNotificationsRead(ids);
    await load();
  }
  async function open(n: NotificationRow) {
    if (!n.read_at) await markNotificationsRead([n.id]);
    const tg = target(n.link);
    if (tg) router.push(tg as never);
    else await load();
  }

  const unread = rows?.filter((n) => !n.read_at).length ?? 0;
  return (
    <ScrollView contentContainerStyle={{ padding: 16 }}>
      <PrefsBox />
      {unread > 0 ? <Button title={`Hepsini okundu işaretle (${unread})`} kind="outline" onPress={() => { void read(null); }} /> : null}
      <View style={{ height: 8 }} />
      {rows === null ? <Loading /> : rows.length === 0 ? (
        <Card><Text style={s.p}>Bildirimin yok. Favori ilanlarında fiyat düşünce ya da açık artırma başlamadan önce burada haber vereceğiz.</Text></Card>
      ) : rows.map((n) => (
        <Pressable key={n.id} accessibilityRole="button" onPress={() => { void open(n); }}>
          <View style={[s.item, !n.read_at && { borderColor: t.navy, backgroundColor: "#F4F7FD" }]}>
            <Text style={[s.title, { color: t.navy }, !n.read_at && { fontWeight: "800" }]}>{n.title}</Text>
            {n.body ? <Text style={s.p}>{n.body}</Text> : null}
            <Text style={s.small}>{dt(n.created_at)}</Text>
          </View>
        </Pressable>
      ))}
    </ScrollView>
  );
}

const s = StyleSheet.create({
  h: { fontSize: 18, fontWeight: "800", marginBottom: 8 },
  p: { fontSize: 14, color: "#374151", lineHeight: 20, marginBottom: 6 },
  small: { fontSize: 12, color: "#6B7280", marginTop: 4 },
  sw: { flexDirection: "row", alignItems: "center", justifyContent: "space-between", gap: 12, marginVertical: 4 },
  swt: { flex: 1, fontSize: 15, color: "#374151" },
  item: { backgroundColor: "#fff", borderRadius: 14, padding: 14, borderWidth: 1, borderColor: "#E5E7EB", marginBottom: 10 },
  title: { fontSize: 16, fontWeight: "600", marginBottom: 4 },
});
