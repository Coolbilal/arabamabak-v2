import { router, useLocalSearchParams } from "expo-router";
import { useCallback, useEffect, useRef, useState } from "react";
import { KeyboardAvoidingView, Platform, ScrollView, StyleSheet, Text, View } from "react-native";
import { LegalSheet } from "@/components/LegalSheet";
import PickerField from "@/components/PickerField";
import { StepCondition, StepInfo, StepLocation, StepPlate } from "@/components/wizard/StepsA";
import { StepFeatures, StepPhotos, StepPrice, StepReview } from "@/components/wizard/StepsB";
import { Check, H2, Nav, Radio } from "@/components/wizard/common";
import { Button, ErrorText, Info, Loading } from "@/components/ui";
import { acceptLegal, getLegalDocument, getPendingLegal, getPublicSettings, listVehicleTypes, type VehicleTypeInfo } from "@/lib/api";
import { useAuth } from "@/lib/auth";
import { call, loadDraft, newDraft, type Draft, type Kind, type StepProps } from "@/lib/listing";
import { useTheme } from "@/lib/theme";
import type { PendingLegal } from "@/lib/types";

const TITLES = ["Başla", "Plaka", "Araç bilgileri", "Konum", "Durum", "Donanım", "Fotoğraflar", "Fiyat", "Önizleme"];

type Quota = { year_limit: number; year_used: number; year_remaining: number; max_live: number; live_now: number; can_submit_free: boolean };
type MyListing = { id: string; kind: string; status: string; title: string | null };

// İlan ver: 8 adımlı form (web ile aynı kurallar). Taslak her adımda sunucuya kaydedilir; yarıda bırakılırsa kaldığı yerden sürer.
export default function ListingWizard() {
  const t = useTheme();
  const { session, loading } = useAuth();
  const { id } = useLocalSearchParams<{ id?: string }>();
  const [ready, setReady] = useState(false);
  const [fatal, setFatal] = useState("");
  const [settings, setSettings] = useState<Record<string, unknown>>({});
  const [d, setD] = useState<Draft | null>(null);
  const [step, setStep] = useState(0);
  const scroll = useRef<ScrollView>(null);

  useEffect(() => {
    if (loading || !session) return;
    let live = true;
    void (async () => {
      const s = await getPublicSettings();
      if (!live) return;
      setSettings(s ?? {});
      if (id) {
        const r = await loadDraft(String(id));
        if (!live) return;
        if (r.draft) { setD(r.draft); setStep(r.draft.plateVerified ? 2 : 1); } else setFatal(r.error ?? "İlan bulunamadı.");
      }
      setReady(true);
    })();
    return () => { live = false; };
  }, [loading, session, id]);

  const patch = useCallback((p: Partial<Draft>) => setD((o) => (o ? { ...o, ...p } : o)), []);
  const reload = useCallback(async () => { if (d) { const r = await loadDraft(d.id); if (r.draft) setD(r.draft); } }, [d]);
  const go = (n: number) => { setStep(Math.min(Math.max(n, 1), TITLES.length - 1)); scroll.current?.scrollTo({ y: 0, animated: false }); };

  if (loading) return <Loading />;
  if (!session) {
    return (
      <View style={{ padding: 20 }}>
        <H2>İlan vermek için giriş yap</H2>
        <Button title="Giriş yap" onPress={() => router.push("/giris")} />
        <Button title="Üye ol" kind="outline" onPress={() => router.push("/uye-ol")} />
      </View>
    );
  }
  if (fatal) return <View style={{ padding: 20 }}><ErrorText>{fatal}</ErrorText><Button title="Yeni ilan başlat" onPress={() => router.replace("/ilan-ver")} /></View>;
  if (!ready) return <Loading />;

  const props: StepProps | null = d ? {
    d, settings, patch, reload,
    next: () => go(step + 1), back: () => go(step - 1), goto: go,
  } : null;
  // İlk adımda geri yok (taslak oluştu); diğerlerinde var
  const withBack = (p: StepProps): StepProps => (step > 1 ? p : { ...p, back: undefined as unknown as () => void });

  return (
    <KeyboardAvoidingView style={{ flex: 1 }} behavior={Platform.OS === "ios" ? "padding" : undefined}>
      <ScrollView ref={scroll} contentContainerStyle={{ padding: 14, paddingBottom: 40 }} keyboardShouldPersistTaps="handled">
        {step > 0 ? (
          <View style={{ marginBottom: 12 }}>
            <Text style={[s.stepTxt, { color: t.navy }]}>Adım {step} / {TITLES.length - 1} · {TITLES[step]}</Text>
            <View style={s.bar}><View style={[s.fill, { width: `${(step / (TITLES.length - 1)) * 100}%`, backgroundColor: t.navy }]} /></View>
          </View>
        ) : null}
        <View style={s.card}>
          {step === 0 || !props ? (
            <StepStart settings={settings} onCreated={(dr) => { setD(dr); setStep(1); }} />
          ) : step === 1 ? <StepPlate {...withBack(props)} />
          : step === 2 ? <StepInfo {...props} />
          : step === 3 ? <StepLocation {...props} />
          : step === 4 ? <StepCondition {...props} />
          : step === 5 ? <StepFeatures {...props} />
          : step === 6 ? <StepPhotos {...props} />
          : step === 7 ? <StepPrice {...props} />
          : <StepReview {...props} />}
        </View>
      </ScrollView>
    </KeyboardAvoidingView>
  );
}

function StepStart({ settings, onCreated }: { settings: Record<string, unknown>; onCreated: (d: Draft) => void }) {
  const t = useTheme();
  const [kind, setKind] = useState<Kind>("auction");
  const [types, setTypes] = useState<VehicleTypeInfo[]>([]);
  const [vt, setVt] = useState("");
  const [quota, setQuota] = useState<Quota | null>(null);
  const [drafts, setDrafts] = useState<MyListing[]>([]);
  const [pending, setPending] = useState<PendingLegal[]>([]);
  const [checked, setChecked] = useState<Record<string, boolean>>({});
  const [sheet, setSheet] = useState<PendingLegal | null>(null);
  const [contactDoc, setContactDoc] = useState(false);
  const [contactOk, setContactOk] = useState(false);
  const [contactSheet, setContactSheet] = useState(false);
  const [busy, setBusy] = useState(false); const [err, setErr] = useState("");

  useEffect(() => {
    void (async () => {
      const [ty, q, lg, doc, mine] = await Promise.all([
        listVehicleTypes(), call<Quota[] | Quota>("my_listing_quota"), getPendingLegal("listing"), getLegalDocument("listing_contact"), call<MyListing[]>("my_listings"),
      ]);
      setTypes(ty);
      setQuota(Array.isArray(q.data) ? q.data[0] ?? null : q.data);
      setPending(lg); setContactDoc(!!doc);
      setDrafts((mine.data ?? []).filter((x) => x.status === "draft").slice(0, 5));
    })();
  }, []);

  const allowed = (x: VehicleTypeInfo) => (kind === "auction" ? x.allow_auction : x.allow_free);
  useEffect(() => { if (vt && !types.find((x) => x.code === vt && allowed(x))) setVt(""); }, [kind, types]); // eslint-disable-line react-hooks/exhaustive-deps
  const fee = Number(settings["auction.listing_fee"] ?? 0);
  const contactText = String(settings["text.listing_contact_consent"] ?? "İletişim bilgilerimin ilan altında yayınlanmasını kabul ediyorum.");
  const legalOk = pending.every((p) => checked[p.code]);

  async function start() {
    setErr("");
    if (!vt) return setErr("Araç sınıfını seç.");
    if (!legalOk) return setErr("Devam etmek için metinleri kabul etmelisin.");
    if (!contactOk) return setErr("Devam etmek için iletişim bilgilerinin ilanda yayınlanmasını kabul etmelisin.");
    setBusy(true);
    if (pending.length > 0) {
      const e = await acceptLegal("listing", pending.map((p) => p.code));
      if (e) { setBusy(false); return setErr(e); }
    }
    const { data, error } = await call<string>("create_listing_draft", { p_kind: kind, p_vehicle_type: vt });
    if (error || !data) { setBusy(false); return setErr(error ?? "İlan başlatılamadı."); }
    await call("accept_listing_contact", { p_id: data }); // başarısız olursa önizleme adımında yeniden istenir
    setBusy(false);
    onCreated(newDraft(data, kind, vt));
  }

  return (
    <View>
      {drafts.length > 0 ? (
        <View style={s.drafts}>
          <Text style={[s.dh, { color: t.navy }]}>Yarım kalan ilanların</Text>
          {drafts.map((x) => (
            <Text key={x.id} accessibilityRole="link" style={s.dl} onPress={() => router.replace({ pathname: "/ilan-ver", params: { id: x.id } })}>
              {x.title || (x.kind === "auction" ? "Açık artırma ilanı" : "Ücretsiz ilan")} · Devam et ›
            </Text>
          ))}
        </View>
      ) : null}
      <H2>İlan türünü seç</H2>
      {err ? <ErrorText>{err}</ErrorText> : null}
      <Radio on={kind === "auction"} onPress={() => setKind("auction")} title="Açık artırma ilanı"
        sub={`Aracın belirli bir saatte açık artırmaya çıkar, en yüksek teklif kazanır.${fee > 0 ? ` İlan ücreti ${fee} ₺.` : ""}`} />
      <Radio on={kind === "free"} onPress={() => setKind("free")} title="Ücretsiz ilan"
        sub={`Sabit fiyatlı ilan.${quota ? ` Son 12 ayda ${quota.year_remaining}/${quota.year_limit} hakkın kaldı.` : ""}`} />
      {kind === "free" && quota && !quota.can_submit_free ? (
        <Info>Şu an ücretsiz ilan hakkın görünmüyor (yayında {quota.live_now} ilanın var ya da yıllık hakkın doldu). Taslağı hazırlayabilirsin ama göndermek için hak gerekir; açık artırma ilanı vermeyi de deneyebilirsin.</Info>
      ) : null}
      <PickerField label="Araç sınıfı" value={vt}
        options={types.filter(allowed).map((x) => ({ id: x.code, name: x.label }))} onChange={setVt} />
      {types.some((x) => !allowed(x)) ? <Text style={s.small}>Kapalı sınıflar listede görünmez (şu an: {types.filter((x) => !allowed(x)).map((x) => x.label).join(", ")}).</Text> : null}
      <View style={{ marginTop: 6 }}>
        {pending.map((p) => (
          <Check key={p.code} on={!!checked[p.code]} onPress={() => (checked[p.code] ? setChecked({ ...checked, [p.code]: false }) : setSheet(p))}>
            {`${p.title} metnini okudum, kabul ediyorum`}
          </Check>
        ))}
        <Check on={contactOk} onPress={() => (contactOk ? setContactOk(false) : contactDoc ? setContactSheet(true) : setContactOk(true))}>{contactText}</Check>
      </View>
      <Nav onNext={() => void start()} busy={busy} disabled={!legalOk || !contactOk} />
      {sheet ? (
        <LegalSheet code={sheet.code} title={sheet.title} visible onClose={() => setSheet(null)}
          onAccept={() => { setChecked({ ...checked, [sheet.code]: true }); setSheet(null); }} />
      ) : null}
      {contactSheet ? (
        <LegalSheet code="listing_contact" title="İletişim bilgisi yayın izni" visible onClose={() => setContactSheet(false)}
          onAccept={() => { setContactOk(true); setContactSheet(false); }} />
      ) : null}
    </View>
  );
}

const s = StyleSheet.create({
  card: { backgroundColor: "#fff", borderRadius: 14, borderWidth: 1, borderColor: "#E5E7EB", padding: 14 },
  stepTxt: { fontSize: 14, fontWeight: "800", marginBottom: 6 },
  bar: { height: 6, borderRadius: 3, backgroundColor: "#E5E7EB", overflow: "hidden" },
  fill: { height: 6, borderRadius: 3 },
  drafts: { backgroundColor: "#F3F4F6", borderRadius: 12, padding: 12, marginBottom: 14 },
  dh: { fontSize: 15, fontWeight: "800", marginBottom: 6 },
  dl: { fontSize: 15, color: "#111", paddingVertical: 6 },
  small: { fontSize: 12, color: "#6B7280", marginTop: -6, marginBottom: 6 },
});
