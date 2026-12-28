import { router } from "expo-router";
import { useState } from "react";
import { ScrollView, StyleSheet, Text } from "react-native";
import { NeedLogin } from "@/components/NeedLogin";
import { Button, Card, ErrorText, Field, Info, Loading } from "@/components/ui";
import { useAuth } from "@/lib/auth";
import { supabase } from "@/lib/supabase";
import { useTheme } from "@/lib/theme";
import { authMessage, passwordProblem } from "@/lib/validate";

// Güvenlik: şifre değiştirme ve tüm cihazlardan çıkış (web ile aynı).
export default function Security() {
  const t = useTheme();
  const { session, loading } = useAuth();
  const [pw, setPw] = useState("");
  const [pw2, setPw2] = useState("");
  const [busy, setBusy] = useState(false);
  const [out, setOut] = useState(false);
  const [msg, setMsg] = useState<{ ok: boolean; text: string } | null>(null);

  if (loading) return <Loading />;
  if (!session) return <NeedLogin text="Güvenlik ayarları için giriş yap." />;

  async function change() {
    setMsg(null);
    const p = passwordProblem(pw);
    if (p) return setMsg({ ok: false, text: p });
    if (pw !== pw2) return setMsg({ ok: false, text: "Şifreler aynı değil." });
    setBusy(true);
    try {
      const { error } = await supabase.auth.updateUser({ password: pw });
      if (error) setMsg({ ok: false, text: authMessage(error) });
      else { setPw(""); setPw2(""); setMsg({ ok: true, text: "Şifren değiştirildi." }); }
    } catch {
      setMsg({ ok: false, text: "Bağlantı hatası, tekrar dene." });
    }
    setBusy(false);
  }

  async function allOut() {
    setOut(true);
    try { await supabase.auth.signOut({ scope: "global" }); } catch { /* oturum yine de kapanır */ }
    setOut(false);
    router.replace("/giris");
  }

  return (
    <ScrollView contentContainerStyle={{ padding: 16 }} keyboardShouldPersistTaps="handled">
      <Card>
        <Text style={[s.h, { color: t.navy }]}>Şifre değiştir</Text>
        <Field label="Yeni şifre" value={pw} onChangeText={setPw} secureTextEntry autoComplete="new-password" hint="En az 8 karakter, en az bir harf ve bir rakam." />
        <Field label="Yeni şifre (tekrar)" value={pw2} onChangeText={setPw2} secureTextEntry autoComplete="new-password" />
        {msg ? (msg.ok ? <Info>{msg.text}</Info> : <ErrorText>{msg.text}</ErrorText>) : null}
        <Button title="Şifreyi değiştir" busy={busy} onPress={() => { void change(); }} />
      </Card>
      <Card>
        <Text style={[s.h, { color: t.navy }]}>Oturumlar</Text>
        <Text style={s.p}>Başka bir cihazda oturumun açık kalmışsa tüm cihazlardan çıkış yapabilirsin.</Text>
        <Button title="Tüm cihazlardan çıkış yap" kind="outline" busy={out} onPress={() => { void allOut(); }} />
      </Card>
    </ScrollView>
  );
}

const s = StyleSheet.create({
  h: { fontSize: 18, fontWeight: "800", marginBottom: 10 },
  p: { fontSize: 14, color: "#374151", lineHeight: 20 },
});
