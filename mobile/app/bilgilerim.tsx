import { router, useFocusEffect } from "expo-router";
import { useCallback, useEffect, useState } from "react";
import { ScrollView, StyleSheet, Switch, Text, View } from "react-native";
import { LegalSheet } from "@/components/LegalSheet";
import { NeedLogin } from "@/components/NeedLogin";
import PickerField from "@/components/PickerField";
import { Button, Card, ErrorText, Field, Info, Loading } from "@/components/ui";
import { acceptConsents, getCorporateInfo, getMyProfile, listCities, listDistricts, updateMyProfile, type CorporateInfo, type Named } from "@/lib/api";
import { useAuth } from "@/lib/auth";
import { useTheme } from "@/lib/theme";
import type { Profile } from "@/lib/types";
import { normalizePhone } from "@/lib/validate";

const CORP: Record<string, string> = {
  pending: "Başvurun inceleniyor. Onaylandığında e-posta ile haber vereceğiz.",
  approved: "Kurumsal üyeliğin aktif.",
  rejected: "Başvurun reddedildi.",
  suspended: "Kurumsal üyeliğin askıya alındı.",
};

// Hesap bilgilerim: ad, telefon, il/ilçe, iletişim tercihi, güncel sözleşme onayı, kurumsal durum. Denetim sunucuda.
export default function MyInfo() {
  const t = useTheme();
  const { session, loading } = useAuth();
  const [profile, setProfile] = useState<Profile | null | undefined>(undefined);
  const [corp, setCorp] = useState<CorporateInfo | null>(null);
  const [fullName, setFullName] = useState("");
  const [phone, setPhone] = useState("");
  const [cityId, setCityId] = useState("");
  const [districtId, setDistrictId] = useState("");
  const [cities, setCities] = useState<Named[]>([]);
  const [districts, setDistricts] = useState<Named[]>([]);
  const [busy, setBusy] = useState(false);
  const [msg, setMsg] = useState<{ ok: boolean; text: string } | null>(null);
  const [sheet, setSheet] = useState<"terms" | "kvkk" | null>(null);
  const [readTerms, setReadTerms] = useState(false);
  const [readKvkk, setReadKvkk] = useState(false);

  const load = useCallback(async () => {
    const [p, c, ct] = await Promise.all([getMyProfile(), getCorporateInfo(), listCities()]);
    setProfile(p); setCorp(c); setCities(ct);
    if (p) {
      setFullName(p.full_name ?? ""); setPhone(p.phone ?? "");
      setCityId(p.city_id ? String(p.city_id) : ""); setDistrictId(p.district_id ? String(p.district_id) : "");
    }
  }, []);
  useFocusEffect(useCallback(() => { if (session) void load(); }, [session, load]));

  useEffect(() => {
    if (!cityId) { setDistricts([]); return; }
    let live = true;
    void listDistricts(Number(cityId)).then((d) => { if (live) setDistricts(d); });
    return () => { live = false; };
  }, [cityId]);

  if (loading) return <Loading />;
  if (!session) return <NeedLogin text="Hesap bilgilerini görmek için giriş yap." />;
  if (profile === undefined) return <Loading />;
  if (!profile) {
    return (
      <ScrollView contentContainerStyle={{ padding: 16 }}>
        <ErrorText>Hesap bilgilerin şu an alınamadı. Biraz sonra tekrar dene.</ErrorText>
        <Button title="Tekrar dene" kind="outline" onPress={() => { setProfile(undefined); void load(); }} />
      </ScrollView>
    );
  }

  async function save() {
    setMsg(null);
    if (fullName.trim().length < 3) return setMsg({ ok: false, text: "Ad soyadını yaz." });
    if (!normalizePhone(phone)) return setMsg({ ok: false, text: "Telefon numarası geçersiz. Örnek: 05XX XXX XX XX" });
    setBusy(true);
    const e = await updateMyProfile(fullName.trim(), phone, cityId ? Number(cityId) : null, districtId ? Number(districtId) : null);
    setBusy(false);
    if (e) return setMsg({ ok: false, text: e });
    setMsg({ ok: true, text: "Bilgilerin kaydedildi." });
    await load();
  }

  async function setMarketing(on: boolean) {
    setBusy(true); setMsg(null);
    const e = await acceptConsents(on);
    setBusy(false);
    if (e) return setMsg({ ok: false, text: e });
    await load();
  }

  async function approve() {
    setBusy(true); setMsg(null);
    const e = await acceptConsents(!!profile?.marketing);
    setBusy(false);
    if (e) return setMsg({ ok: false, text: e });
    await load();
  }

  const corpStatus = corp?.status ?? "none";
  return (
    <ScrollView contentContainerStyle={{ padding: 16 }} keyboardShouldPersistTaps="handled">
      {!profile.consents_ok ? (
        <Card>
          <Text style={[s.h, { color: t.navy }]}>Güncel sözleşmeyi onayla</Text>
          <Info>Üyelik sözleşmesi ya da KVKK aydınlatma metni güncellendi. Devam etmek için onaylaman gerekiyor.</Info>
          <Button title={readTerms ? "Üyelik sözleşmesi ✓ okundu" : "Üyelik sözleşmesini oku"} kind="outline" onPress={() => setSheet("terms")} />
          <Button title={readKvkk ? "KVKK aydınlatma metni ✓ okundu" : "KVKK aydınlatma metnini oku"} kind="outline" onPress={() => setSheet("kvkk")} />
          <Button title="Onayla" busy={busy} disabled={!readTerms || !readKvkk} onPress={() => { void approve(); }} />
          <LegalSheet code="terms" title="Üyelik sözleşmesi" visible={sheet === "terms"} onClose={() => setSheet(null)} onAccept={() => { setReadTerms(true); setSheet(null); }} />
          <LegalSheet code="kvkk" title="KVKK aydınlatma metni" visible={sheet === "kvkk"} onClose={() => setSheet(null)} onAccept={() => { setReadKvkk(true); setSheet(null); }} />
        </Card>
      ) : null}

      <Card>
        <Text style={[s.h, { color: t.navy }]}>Kişisel bilgiler</Text>
        <Field label="E-posta" value={profile.email} editable={false} />
        <Field label="Ad soyad" value={fullName} onChangeText={setFullName} autoCapitalize="words" autoComplete="name" />
        <Field
          label="Telefon" value={phone} onChangeText={setPhone} keyboardType="phone-pad" autoComplete="tel"
          hint={`${profile.phone_verified ? "Doğrulandı." : "Henüz doğrulanmadı. Doğrulama, ilan verirken ve masaya oturmadan önce istenecek."} Numarayı değiştirirsen doğrulama yeniden gerekir.`}
        />
        <PickerField label="İl" value={cityId} options={cities} placeholder="İl seç" onChange={(id) => { setCityId(id); setDistrictId(""); }} />
        <PickerField label="İlçe" value={districtId} options={districts} placeholder={cityId ? "İlçe seç" : "Önce il seç"} disabled={!cityId} onChange={setDistrictId} />
        {msg ? (msg.ok ? <Info>{msg.text}</Info> : <ErrorText>{msg.text}</ErrorText>) : null}
        <Button title="Kaydet" busy={busy} onPress={() => { void save(); }} />
      </Card>

      {profile.consents_ok ? (
        <Card>
          <Text style={[s.h, { color: t.navy }]}>İletişim tercihi</Text>
          <View style={s.sw}>
            <Text style={s.swt}>Kampanya ve duyuru iletileri almak istiyorum.</Text>
            <Switch value={!!profile.marketing} disabled={busy} onValueChange={(v) => { void setMarketing(v); }} />
          </View>
        </Card>
      ) : null}

      <Card>
        <Text style={[s.h, { color: t.navy }]}>Kurumsal üyelik</Text>
        {corpStatus === "none" ? (
          <Text style={s.p}>Galeri ve firmalar için paket ve kurumsal rozet. Kurumsal başvuru şimdilik arabamabak.com sitesinden yapılır.</Text>
        ) : (
          <View>
            {corp?.company_name ? <Text style={s.b}>{corp.company_name}</Text> : null}
            <Text style={s.p}>
              {CORP[corpStatus] ?? `Durum: ${corpStatus}`}
              {corpStatus === "rejected" && corp?.decision_note ? ` Neden: ${corp.decision_note}` : ""}
            </Text>
            {corpStatus === "rejected" ? <Text style={s.p}>Yeniden başvurmak için arabamabak.com sitesini kullan.</Text> : null}
          </View>
        )}
      </Card>
      <Button title="Geri" kind="outline" onPress={() => router.back()} />
    </ScrollView>
  );
}

const s = StyleSheet.create({
  h: { fontSize: 18, fontWeight: "800", marginBottom: 10 },
  p: { fontSize: 14, color: "#374151", lineHeight: 20 },
  b: { fontSize: 16, fontWeight: "800", color: "#111", marginBottom: 4 },
  sw: { flexDirection: "row", alignItems: "center", justifyContent: "space-between", gap: 12 },
  swt: { flex: 1, fontSize: 15, color: "#374151" },
});
