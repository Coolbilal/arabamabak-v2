import { router, useFocusEffect } from "expo-router";
import { useCallback, useState } from "react";
import { ScrollView, StyleSheet, Text, View } from "react-native";
import { LegalSheet } from "@/components/LegalSheet";
import { MenuGroup, MenuRow } from "@/components/MenuRow";
import { Button, Card, Loading } from "@/components/ui";
import { getMyProfile, getUnreadCount, getWalletAvailable } from "@/lib/api";
import { useAuth } from "@/lib/auth";
import { formatPrice } from "@/lib/format";
import { supabase } from "@/lib/supabase";
import { useTheme } from "@/lib/theme";
import type { Profile } from "@/lib/types";

export default function Account() {
  const t = useTheme();
  const { session, loading } = useAuth();
  const [profile, setProfile] = useState<Profile | null>(null);
  const [wallet, setWallet] = useState<number | null>(null);
  const [unread, setUnread] = useState(0);
  const [privacy, setPrivacy] = useState(false);

  useFocusEffect(useCallback(() => {
    if (!session) { setProfile(null); setUnread(0); return; }
    void getMyProfile().then(setProfile);
    void getWalletAvailable().then(setWallet);
    void getUnreadCount().then(setUnread);
  }, [session]));

  if (loading) return <Loading />;

  if (!session) {
    return (
      <ScrollView contentContainerStyle={{ padding: 16 }}>
        <Card>
          <Text style={[s.h, { color: t.navy }]}>Hoş geldin</Text>
          <Text style={s.p}>Favori ilanlarını görmek ve açık artırmalara katılmak için üye ol ya da giriş yap.</Text>
          <Button title="Giriş yap" onPress={() => router.push("/giris")} />
          <Button title="Üye ol" kind="outline" onPress={() => router.push("/uye-ol")} />
        </Card>
        <Button title="Gizlilik politikası" kind="outline" onPress={() => setPrivacy(true)} />
        <LegalSheet code="privacy" title="Gizlilik politikası" visible={privacy} onClose={() => setPrivacy(false)} />
      </ScrollView>
    );
  }

  return (
    <ScrollView contentContainerStyle={{ padding: 16 }}>
      <Card>
        <Text style={[s.h, { color: t.navy }]}>{profile?.full_name || "Hesabım"}</Text>
        <Text style={s.p}>{profile?.email ?? session.user.email}</Text>
        {profile?.phone ? <Text style={s.p}>{profile.phone}{profile.phone_verified ? " ✓" : " (doğrulanmadı)"}</Text> : null}
        <Text style={s.p}>Hesap türü: {profile?.account_type === "corporate" ? "Kurumsal" : "Bireysel"}</Text>
      </Card>
      <Card>
        <Text style={s.label}>Kullanılabilir bakiye</Text>
        <Text style={[s.big, { color: t.navy }]}>{wallet == null ? "-" : formatPrice(wallet)}</Text>
        <Text style={s.hint}>Bakiye yükleme, ekspertiz takibi ve mesajlar şimdilik arabamabak.com sitesinden yapılır.</Text>
      </Card>

      <MenuGroup>
        <MenuRow title="İlanlarım" onPress={() => router.push("/ilanlarim")} />
        <MenuRow title="Bildirimlerim" badge={unread} onPress={() => router.push("/bildirimler")} />
        <MenuRow title="Hesap bilgilerim" onPress={() => router.push("/bilgilerim")} />
        <MenuRow title="Güvenlik" onPress={() => router.push("/guvenlik")} />
        <MenuRow title="Uygulama ayarları" onPress={() => router.push("/ayarlar")} />
      </MenuGroup>
      <MenuGroup>
        <MenuRow title="Engellediklerim" onPress={() => router.push("/engellediklerim")} />
        <MenuRow title="Gizlilik politikası" onPress={() => setPrivacy(true)} />
        <MenuRow title="Hesabı sil" danger onPress={() => router.push("/hesabi-sil")} />
      </MenuGroup>
      <View>
        <Button title="Çıkış yap" kind="outline" onPress={() => { void supabase.auth.signOut(); }} />
      </View>
      <LegalSheet code="privacy" title="Gizlilik politikası" visible={privacy} onClose={() => setPrivacy(false)} />
    </ScrollView>
  );
}

const s = StyleSheet.create({
  h: { fontSize: 20, fontWeight: "800", marginBottom: 6 },
  p: { fontSize: 15, color: "#374151", marginBottom: 4 },
  label: { fontSize: 13, color: "#6B7280" },
  big: { fontSize: 28, fontWeight: "800", marginVertical: 4 },
  hint: { fontSize: 12, color: "#6B7280" },
});
