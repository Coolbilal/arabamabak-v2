import { router, useLocalSearchParams } from "expo-router";
import { useCallback, useEffect, useMemo, useState } from "react";
import { Pressable, ScrollView, Share, StyleSheet, Text, View } from "react-native";
import { LegalSheet } from "@/components/LegalSheet";
import PickerField from "@/components/PickerField";
import { Button, Card, ErrorText, Field, Info, Loading } from "@/components/ui";
import {
  acceptLegal, createExpertiseRequest, getGuaranteeLink, getMyProfile, getPendingLegal, getPublicSettings, getWalletAvailable,
  listBrands, listCities, listDealerSlots, listDistricts, listExpertiseDealers, listExpertisePackages, listModels, quoteExpertise,
  type DealerSlot, type ExpertiseDealer, type ExpertisePackage, type GuaranteeLink, type Named,
} from "@/lib/api";
import { useAuth } from "@/lib/auth";
import { formatPrice } from "@/lib/format";
import { SITE_URL } from "@/lib/site";
import { useTheme } from "@/lib/theme";
import type { PendingLegal } from "@/lib/types";

// Ekspertiz talep formu (sitedeki /ekspertiz ile aynı kurallar; tüm denetim sunucuda).
const TZ = "Europe/Istanbul";
const dayStr = (ms: number) => new Date(ms).toLocaleDateString("sv-SE", { timeZone: TZ }); // YYYY-MM-DD
const dayLabel = (ms: number) => new Date(ms).toLocaleDateString("tr-TR", { timeZone: TZ, day: "numeric", month: "short", weekday: "short" });
const hourStr = (iso: string) => new Date(iso).toLocaleTimeString("tr-TR", { timeZone: TZ, hour: "2-digit", minute: "2-digit" });
const onlyDigits = (x: string) => x.replace(/[^0-9+]/g, "");
const phoneOk = (x: string) => /^\+?[0-9]{10,13}$/.test(onlyDigits(x));

function Check({ on, onPress, children }: { on: boolean; onPress: () => void; children: string }) {
  return (
    <Pressable accessibilityRole="checkbox" accessibilityState={{ checked: on }} onPress={onPress} style={s.chk}>
      <Text style={s.box}>{on ? "☑" : "☐"}</Text>
      <Text style={s.chkTxt}>{children}</Text>
    </Pressable>
  );
}

function Opt({ on, title, sub, onPress }: { on: boolean; title: string; sub?: string; onPress: () => void }) {
  const t = useTheme();
  return (
    <Pressable accessibilityRole="radio" accessibilityState={{ selected: on }} onPress={onPress}
      style={[s.opt, on ? { borderColor: t.navy, backgroundColor: "#EEF2FA" } : null]}>
      <Text style={[s.optDot, { color: t.navy }]}>{on ? "◉" : "○"}</Text>
      <View style={{ flex: 1 }}>
        <Text style={s.optTitle}>{title}</Text>
        {sub ? <Text style={s.optSub}>{sub}</Text> : null}
      </View>
    </Pressable>
  );
}

export default function Expertise() {
  const t = useTheme();
  const { session, loading } = useAuth();
  const { type: typeParam } = useLocalSearchParams<{ type?: string }>();
  const vtype = typeParam ? String(typeParam) : null; // seçilen araç cinsi: marka ve model listelerini daraltır

  const [brands, setBrands] = useState<Named[]>([]);
  const [models, setModels] = useState<Named[]>([]);
  const [cities, setCities] = useState<Named[]>([]);
  const [districts, setDistricts] = useState<Named[]>([]);
  const [pkgs, setPkgs] = useState<ExpertisePackage[]>([]);
  const [dealers, setDealers] = useState<ExpertiseDealer[] | null>(null);
  const [cfg, setCfg] = useState<Record<string, unknown>>({});
  const [wallet, setWallet] = useState<number | null>(null);
  const [email, setEmail] = useState("");
  const [ready, setReady] = useState(false);

  const [brand, setBrand] = useState(""); const [model, setModel] = useState("");
  const [year, setYear] = useState(""); const [km, setKm] = useState(""); const [plate, setPlate] = useState("");
  const [rName, setRName] = useState(""); const [rPhone, setRPhone] = useState("");
  const [sameAsMe, setSameAsMe] = useState(false);
  const [ownerName, setOwnerName] = useState(""); const [ownerPhone, setOwnerPhone] = useState("");
  const [city, setCity] = useState(""); const [district, setDistrict] = useState(""); const [address, setAddress] = useState("");
  const [dealer, setDealer] = useState(""); const [pkg, setPkg] = useState(""); const [note, setNote] = useState("");
  const [mode, setMode] = useState<"valet" | "self">("valet");
  const [day, setDay] = useState(""); const [slots, setSlots] = useState<DealerSlot[] | null>(null); const [slot, setSlot] = useState("");
  const [ack, setAck] = useState(false);
  const [total, setTotal] = useState<number | null>(null);
  const [open, setOpen] = useState<Record<string, boolean>>({});

  const [pending, setPending] = useState<PendingLegal[]>([]);
  const [checked, setChecked] = useState<Record<string, boolean>>({});
  const [sheet, setSheet] = useState<PendingLegal | null>(null);

  const [busy, setBusy] = useState(false);
  const [err, setErr] = useState("");
  const [done, setDone] = useState<{ id: string; link: GuaranteeLink | null } | null>(null);

  useEffect(() => {
    if (!session) return;
    let live = true;
    (async () => {
      const [p, w, b, c, k, pub, lg] = await Promise.all([
        getMyProfile(), getWalletAvailable(), listBrands(vtype), listCities(), listExpertisePackages(), getPublicSettings(), getPendingLegal("expertise"),
      ]);
      if (!live) return;
      if (p) { setEmail(p.email); setRName(p.full_name ?? ""); setRPhone(p.phone ?? ""); }
      setWallet(w); setBrands(b); setCities(c); setPkgs(k); setCfg(pub ?? {}); setPending(lg);
      setPkg(k.find((x) => x.is_default)?.id ?? k[0]?.id ?? "");
      setReady(true);
    })();
    return () => { live = false; };
  }, [session, vtype]);

  useEffect(() => { setModel(""); setModels([]); if (brand) void listModels(Number(brand), vtype).then(setModels); }, [brand, vtype]);
  useEffect(() => { setDistrict(""); setDistricts([]); if (city) void listDistricts(Number(city)).then(setDistricts); }, [city]);

  // Bayiler: önce aracın ilindeki, yoksa hizmet verilen tüm bayiler
  useEffect(() => {
    setDealer(""); setDealers(null);
    if (!city) return;
    let live = true;
    (async () => {
      let list = await listExpertiseDealers(Number(city));
      if (list.length === 0) list = await listExpertiseDealers(null);
      if (!live) return;
      setDealers(list);
      if (list.length === 1) setDealer(list[0].id);
    })();
    return () => { live = false; };
  }, [city]);

  const dealerObj = dealers?.find((d) => d.id === dealer) ?? null;
  const selfOn = cfg["expertise.self_delivery_enabled"] === true;
  const valetOn = cfg["expertise.valet_option_enabled"] !== false;
  const canSelf = !!dealerObj && dealerObj.kind === "franchise" && selfOn;
  const canValet = !dealerObj || valetOn;
  const maxDays = Number(cfg["expertise.appointment_max_days"] ?? 14);

  // Bayi değişince varsayılan teslim yöntemi: kendi bayimizde araç sahibi getirir, anlaşmalı bayide vale zorunlu
  useEffect(() => {
    setAck(false); setSlot(""); setSlots(null); setDay("");
    setMode(dealerObj && dealerObj.kind === "franchise" && selfOn ? "self" : "valet");
  }, [dealer, selfOn]); // eslint-disable-line react-hooks/exhaustive-deps

  useEffect(() => {
    setSlot(""); setSlots(null);
    if (mode !== "self" || !dealer || !day) return;
    let live = true;
    void listDealerSlots(dealer, day).then((r) => { if (live) setSlots(r); });
    return () => { live = false; };
  }, [mode, dealer, day]);

  useEffect(() => {
    setTotal(null);
    if (!dealer || !pkg || (mode === "valet" && !city)) return;
    const carCity = city ? Number(city) : dealerObj?.city_id;
    if (!carCity) return;
    let live = true;
    void quoteExpertise(pkg, dealer, carCity, mode).then((v) => { if (live) setTotal(v); });
    return () => { live = false; };
  }, [dealer, city, pkg, mode]); // eslint-disable-line react-hooks/exhaustive-deps

  useEffect(() => { if (sameAsMe) { setOwnerName(rName); setOwnerPhone(rPhone); } }, [sameAsMe, rName, rPhone]);

  const days = useMemo(() => Array.from({ length: Math.max(1, maxDays) + 1 }, (_, i) => Date.now() + i * 86400000), [maxDays]);
  const short = total != null && wallet != null && wallet < total;
  const legalOk = pending.every((p) => checked[p.code]);

  const submit = useCallback(async () => {
    setErr("");
    const y = Number(year), k = Number(km);
    if (!brand || !model) return setErr("Aracın markasını ve modelini seç.");
    if (!(y >= 1950 && y <= new Date().getFullYear() + 1)) return setErr("Model yılı geçersiz.");
    if (km === "" || !(k >= 0)) return setErr("Kilometreyi gir.");
    if (!/^[0-9]{2}\s?[A-Za-z]{1,3}\s?[0-9]{2,4}$/.test(plate.trim())) return setErr("Plaka geçersiz. Örnek: 34 ABC 123");
    if (ownerName.trim().length < 3 || !phoneOk(ownerPhone)) return setErr("Araç sahibinin adını ve telefonunu gir.");
    if (!city) return setErr("Aracın bulunduğu ili seç.");
    if (mode === "valet" && !district) return setErr("Aracın bulunduğu ilçeyi seç.");
    if (mode === "valet" && address.trim().length < 10) return setErr("Aracın bulunduğu açık adresi yaz (en az 10 karakter).");
    if (!dealer) return setErr("Ekspertiz bayisini seç.");
    if (mode === "self" && !slot) return setErr("Randevu gününü ve saatini seç.");
    if (!ack) return setErr(mode === "self" ? "Aracı randevu saatinde araç sahibinin kendisinin getireceğini onaylamalısın." : "Vale ile taşıma koşullarını kabul etmelisin.");
    if (!pkg) return setErr("Ekspertiz paketini seç.");
    if (rName.trim().length < 3 || !phoneOk(rPhone)) return setErr("Talep eden kişinin adını ve telefonunu gir.");
    if (short) return setErr("Cüzdan bakiyen yetersiz. Önce bakiye yüklemelisin.");
    if (!legalOk) return setErr("Metinleri kabul etmelisin.");
    setBusy(true);
    if (pending.length > 0) {
      const e = await acceptLegal("expertise", pending.map((p) => p.code));
      if (e) { setBusy(false); return setErr(e); }
    }
    const r = await createExpertiseRequest({
      package: pkg, dealer, carCity: mode === "self" && dealerObj ? dealerObj.city_id : Number(city),
      carDistrict: mode === "valet" ? Number(district) : null, address: mode === "valet" ? address.trim() : "Bayide teslim",
      brand: Number(brand), model: Number(model), year: y, km: k, plate: plate.trim(),
      ownerName: ownerName.trim(), ownerPhone: onlyDigits(ownerPhone), requesterName: rName.trim(), requesterPhone: onlyDigits(rPhone),
      note: note.trim() || null, delivery: mode, appointment: mode === "self" ? slot : null, ack,
    });
    if (r.error || !r.data) { setBusy(false); return setErr(r.error ?? "Talep oluşturulamadı."); }
    const link = await getGuaranteeLink(r.data);
    setBusy(false);
    setDone({ id: r.data, link });
  }, [year, km, brand, model, plate, ownerName, ownerPhone, city, mode, district, address, dealer, slot, ack, pkg, rName, rPhone, short, legalOk, pending, dealerObj, note]);

  if (loading) return <Loading />;
  if (!session) {
    return (
      <ScrollView contentContainerStyle={{ padding: 16 }}>
        <Card>
          <Text style={[s.h, { color: t.navy }]}>Ekspertiz yaptır</Text>
          <Text style={s.p}>Aracını bulunduğu yerden alıp ekspertizini yaptırıyoruz. Talep oluşturmak için giriş yapmalısın.</Text>
          <Button title="Giriş yap" onPress={() => router.push("/giris")} />
          <Button title="Üye ol" kind="outline" onPress={() => router.push("/uye-ol")} />
        </Card>
      </ScrollView>
    );
  }
  if (!ready) return <Loading />;

  if (done) {
    const url = done.link ? `${SITE_URL}/guvence/${done.link.token}` : null;
    return (
      <ScrollView contentContainerStyle={{ padding: 16 }}>
        <Info>Ekspertiz talebin oluşturuldu.</Info>
        <Card>
          <Text style={[s.h, { color: t.navy }]}>Sıradaki adım: güvence bedeli</Text>
          <Text style={s.p}>
            Talebin onaylanması için aracın sahibi {done.link ? <Text style={s.b}>{formatPrice(done.link.amount)}</Text> : "güvence bedelini"} güvence bedeli yatırmalı.
            Aşağıdaki bağlantıyı araç sahibine gönder. Bağlantıda banka bilgisi ve açıklama kodu yazıyor; araç sahibinin üye olması gerekmez.
          </Text>
          {url ? (
            <>
              <Text selectable style={s.url}>{url}</Text>
              <Button title="Bağlantıyı gönder" onPress={() => { void Share.share({ message: `arabamabak.com ekspertiz güvence bedeli bağlantısı: ${url}` }); }} />
            </>
          ) : <Text style={s.p}>Güvence bağlantısı şu an alınamadı. Birazdan arabamabak.com'da Hesabım › Ekspertiz taleplerim bölümünden görebilirsin.</Text>}
        </Card>
        <Text style={s.small}>Talebinin sürecini şimdilik arabamabak.com'da Hesabım › Ekspertiz taleplerim bölümünden takip edebilirsin (uygulamada takip ekranı yakında eklenecek).</Text>
        <Button title="Anasayfaya dön" kind="outline" onPress={() => router.replace("/")} />
      </ScrollView>
    );
  }

  return (
    <ScrollView contentContainerStyle={{ padding: 16, paddingBottom: 40 }} keyboardShouldPersistTaps="handled">
      <Text style={s.p}>Aracın ekspertizini bayimizde yaptırırsın. Kendi bayimizde araç sahibi aracı randevu saatinde getirir; istersen vale de aracı bulunduğu yerden alır.</Text>
      {err ? <ErrorText>{err}</ErrorText> : null}

      <Card>
        <Text style={[s.h, { color: t.navy }]}>1. Araç bilgileri</Text>
        <PickerField label="Marka" value={brand} options={brands} onChange={setBrand} />
        <PickerField label="Model" value={model} options={models} onChange={setModel} disabled={!brand} />
        <Field label="Model yılı" value={year} onChangeText={(v) => setYear(v.replace(/\D/g, "").slice(0, 4))} keyboardType="number-pad" placeholder="2018" />
        <Field label="Kilometre" value={km} onChangeText={(v) => setKm(v.replace(/\D/g, "").slice(0, 7))} keyboardType="number-pad" placeholder="85000" />
        <Field label="Plaka" value={plate} onChangeText={(v) => setPlate(v.toUpperCase().slice(0, 12))} autoCapitalize="characters" placeholder="34 ABC 123"
          hint="Plaka sitede herkese gösterilmez; yalnızca ekspertiz için kullanılır." />
      </Card>

      <Card>
        <Text style={[s.h, { color: t.navy }]}>2. Talep eden kişi (senin bilgilerin)</Text>
        <Field label="Ad soyad" value={rName} onChangeText={setRName} autoCapitalize="words" />
        <Field label="Telefon" value={rPhone} onChangeText={setRPhone} keyboardType="phone-pad" placeholder="05XX XXX XX XX" />
        <Field label="E-posta" value={email} editable={false} />
      </Card>

      <Card>
        <Text style={[s.h, { color: t.navy }]}>3. Araç sahibi</Text>
        <Check on={sameAsMe} onPress={() => setSameAsMe(!sameAsMe)}>Araç sahibi benim</Check>
        <Field label="Araç sahibinin adı soyadı" value={ownerName} onChangeText={setOwnerName} editable={!sameAsMe} autoCapitalize="words" />
        <Field label="Araç sahibinin telefonu" value={ownerPhone} onChangeText={setOwnerPhone} editable={!sameAsMe} keyboardType="phone-pad" placeholder="05XX XXX XX XX"
          hint={mode === "self" ? "Randevu saatinde aracı bayiye bu kişi getirecek." : "Vale aracı teslim alırken bu kişiyle iletişime geçer."} />
      </Card>

      <Card>
        <Text style={[s.h, { color: t.navy }]}>4. Aracın bulunduğu yer</Text>
        <PickerField label="İl" value={city} options={cities} onChange={setCity} />
        {mode === "valet" ? (
          <>
            <PickerField label="İlçe" value={district} options={districts} onChange={setDistrict} disabled={!city} />
            <Field label="Açık adres" value={address} onChangeText={setAddress} multiline placeholder="Mahalle, cadde/sokak, bina no, tarif" autoCapitalize="sentences" />
          </>
        ) : <Text style={s.small}>Araç sahibi aracı seçtiğin bayiye getireceği için araç adresi gerekmez.</Text>}
      </Card>

      <Card>
        <Text style={[s.h, { color: t.navy }]}>5. Ekspertiz bayisi</Text>
        {!city ? <Text style={s.small}>Önce aracın bulunduğu ili seç.</Text>
          : dealers === null ? <Text style={s.small}>Bayiler yükleniyor…</Text>
          : dealers.length === 0 ? <ErrorText>Şu an ekspertiz hizmeti verilen bayi yok.</ErrorText>
          : (
            <>
              {dealers.some((d) => d.city_id !== Number(city)) ? <Text style={s.small}>Aracın ilinde bayi yok; hizmet verilen bayiler listeleniyor.</Text> : null}
              {dealers.map((d) => (
                <Opt key={d.id} on={dealer === d.id} onPress={() => setDealer(d.id)}
                  title={d.name} sub={`${d.city}${d.district ? `, ${d.district}` : ""}${d.kind === "franchise" && d.address ? ` · ${d.address}` : ""}${d.kind === "franchise" && d.phone ? ` · ${d.phone}` : ""}`} />
              ))}
            </>
          )}
      </Card>

      {dealerObj ? (
        <Card>
          <Text style={[s.h, { color: t.navy }]}>6. Aracın bayiye ulaşması</Text>
          {dealerObj.kind !== "franchise" ? (
            <Text style={s.p}>Bu anlaşmalı bayide aracı <Text style={s.b}>vale teslim alır</Text>, ekspertiz sonrası sana geri getirir.</Text>
          ) : (
            <>
              {canSelf ? <Opt on={mode === "self"} onPress={() => { setMode("self"); setAck(false); }} title="Araç sahibi aracı bayiye kendisi getirecek" sub="Randevu saatinde getirilir; vale ve mesafe ücreti yoktur." /> : null}
              {canValet ? <Opt on={mode === "valet"} onPress={() => { setMode("valet"); setAck(false); }} title="Vale aracı bulunduğu yerden alsın" sub="Vale aracı alır, bayiye götürür ve geri teslim eder." /> : null}
            </>
          )}
          {mode === "self" && canSelf ? (
            <>
              <Text style={s.lbl}>Randevu günü</Text>
              <ScrollView horizontal showsHorizontalScrollIndicator={false} contentContainerStyle={{ gap: 8, paddingBottom: 8 }}>
                {days.map((ms) => {
                  const d = dayStr(ms); const on = day === d;
                  return (
                    <Pressable key={d} accessibilityRole="button" onPress={() => setDay(d)}
                      style={[s.chip, on ? { backgroundColor: t.navy, borderColor: t.navy } : { borderColor: "#C9CDD4" }]}>
                      <Text style={[s.chipTxt, { color: on ? "#fff" : "#374151" }]}>{dayLabel(ms)}</Text>
                    </Pressable>
                  );
                })}
              </ScrollView>
              {day ? (slots === null ? <Text style={s.small}>Saatler yükleniyor…</Text> : (
                <>
                  <Text style={s.lbl}>Randevu saati</Text>
                  <View style={s.slots}>
                    {slots.map((x) => {
                      const on = slot === x.at;
                      return (
                        <Pressable key={x.at} accessibilityRole="button" disabled={!x.free} onPress={() => setSlot(x.at)}
                          style={[s.chip, on ? { backgroundColor: t.navy, borderColor: t.navy } : { borderColor: "#C9CDD4" }, !x.free && { opacity: 0.35 }]}>
                          <Text style={[s.chipTxt, { color: on ? "#fff" : "#374151" }]}>{hourStr(x.at)}</Text>
                        </Pressable>
                      );
                    })}
                  </View>
                  {slots.every((x) => !x.free) ? <Text style={s.small}>Bu gün için uygun saat yok, başka bir gün seç.</Text> : null}
                </>
              )) : null}
              <Check on={ack} onPress={() => setAck(!ack)}>Araç sahibi aracı seçtiğim randevu saatinde bayiye kendisi getirecek ve işlem bitince kendisi teslim alacak.</Check>
            </>
          ) : null}
          {mode === "valet" ? <Check on={ack} onPress={() => setAck(!ack)}>Aracın vale tarafından bayiye taşınmasını ve geri getirilmesini, taşıma koşullarını kabul ediyorum.</Check> : null}
        </Card>
      ) : null}

      <Card>
        <Text style={[s.h, { color: t.navy }]}>7. Ekspertiz paketi</Text>
        {pkgs.length === 0 ? <Text style={s.small}>Paket bulunamadı.</Text> : pkgs.map((p) => {
          const groups = new Map<string, string[]>();
          (p.items ?? []).forEach((i) => groups.set(i.group, [...(groups.get(i.group) ?? []), i.name]));
          const on = pkg === p.id;
          return (
            <View key={p.id} style={[s.pkg, on ? { borderColor: t.navy, borderWidth: 2 } : null]}>
              <View style={s.pkgHead}>
                <Text style={s.pkgName}>{p.name}{p.is_default ? "  · Standart" : ""}</Text>
                <Text style={[s.pkgPrice, { color: t.navy }]}>{formatPrice(p.price)}</Text>
              </View>
              {p.description ? <Text style={s.small}>{p.description}</Text> : null}
              {[...groups].map(([g, names]) => {
                const k = `${p.id}:${g}`;
                return (
                  <View key={g}>
                    <Pressable accessibilityRole="button" onPress={() => setOpen({ ...open, [k]: !open[k] })} style={s.grp}>
                      <Text style={s.grpTxt}>{open[k] ? "▾" : "▸"} {g}</Text><Text style={s.grpCnt}>{names.length}</Text>
                    </Pressable>
                    {open[k] ? names.map((n) => <Text key={n} style={s.li}>✓ {n}</Text>) : null}
                  </View>
                );
              })}
              <Button title={on ? "✓ Seçildi" : "Paketi seç"} kind={on ? "primary" : "outline"} onPress={() => setPkg(p.id)} />
            </View>
          );
        })}
        <Field label="Eklemek istediğin not (isteğe bağlı)" value={note} onChangeText={setNote} maxLength={500} multiline autoCapitalize="sentences" />
      </Card>

      <Card>
        <Text style={[s.h, { color: t.navy }]}>8. Özet ve ödeme</Text>
        <Text style={s.p}>Hizmet bedeli: <Text style={s.b}>{total != null ? formatPrice(total) : "—"}</Text>{wallet != null ? `  ·  Cüzdan bakiyen: ${formatPrice(wallet)}` : ""}</Text>
        <Text style={s.small}>Ücret talep oluşturulurken cüzdanından alınır. Araç teslim alınmadan iptal edersen tamamı iade edilir.</Text>
        {pending.map((p) => (
          <Check key={p.code} on={!!checked[p.code]} onPress={() => (checked[p.code] ? setChecked({ ...checked, [p.code]: false }) : setSheet(p))}>
            {`${p.title} metnini okudum, kabul ediyorum.`}
          </Check>
        ))}
        {short ? <ErrorText>Bakiyen yetersiz. Bakiye yüklemeyi şimdilik arabamabak.com/cuzdan adresinden yapabilirsin (uygulamada yakında).</ErrorText> : null}
        <Button title="Talebi oluştur ve öde" onPress={submit} busy={busy} disabled={short || !legalOk} />
      </Card>

      {sheet ? (
        <LegalSheet code={sheet.code} title={sheet.title} visible onClose={() => setSheet(null)}
          onAccept={() => { setChecked({ ...checked, [sheet.code]: true }); setSheet(null); }} />
      ) : null}
    </ScrollView>
  );
}

const s = StyleSheet.create({
  h: { fontSize: 18, fontWeight: "800", marginBottom: 10 },
  p: { fontSize: 15, color: "#374151", marginBottom: 10, lineHeight: 21 },
  b: { fontWeight: "800", color: "#111" },
  small: { fontSize: 13, color: "#6B7280", marginBottom: 8, lineHeight: 18 },
  lbl: { fontSize: 14, fontWeight: "600", color: "#374151", marginTop: 8, marginBottom: 6 },
  url: { fontSize: 13, color: "#14295A", backgroundColor: "#EEF2FA", borderRadius: 8, padding: 10, marginBottom: 8 },
  chk: { flexDirection: "row", alignItems: "flex-start", paddingVertical: 6, gap: 8 },
  box: { fontSize: 20, color: "#14295A" },
  chkTxt: { flex: 1, fontSize: 14, color: "#111", lineHeight: 20 },
  opt: { flexDirection: "row", alignItems: "flex-start", gap: 10, borderWidth: 1.5, borderColor: "#E5E7EB", borderRadius: 10, padding: 12, marginBottom: 8 },
  optDot: { fontSize: 18 },
  optTitle: { fontSize: 15, fontWeight: "700", color: "#111" },
  optSub: { fontSize: 13, color: "#6B7280", marginTop: 2 },
  chip: { borderWidth: 1.5, borderRadius: 999, paddingHorizontal: 14, paddingVertical: 8 },
  chipTxt: { fontSize: 14, fontWeight: "700" },
  slots: { flexDirection: "row", flexWrap: "wrap", gap: 8, marginBottom: 6 },
  pkg: { borderWidth: 1, borderColor: "#E5E7EB", borderRadius: 12, padding: 12, marginBottom: 12 },
  pkgHead: { flexDirection: "row", justifyContent: "space-between", alignItems: "baseline", marginBottom: 4 },
  pkgName: { fontSize: 16, fontWeight: "800", color: "#111", flex: 1 },
  pkgPrice: { fontSize: 18, fontWeight: "800" },
  grp: { flexDirection: "row", justifyContent: "space-between", paddingVertical: 8, borderTopWidth: 1, borderTopColor: "#F0F1F4" },
  grpTxt: { fontSize: 14, fontWeight: "700", color: "#374151" },
  grpCnt: { fontSize: 12, color: "#6B7280" },
  li: { fontSize: 13, color: "#374151", paddingLeft: 12, paddingBottom: 3 },
});
