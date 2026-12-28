import * as ImagePicker from "expo-image-picker";
import { router } from "expo-router";
import { useEffect, useMemo, useState } from "react";
import { Image, Pressable, StyleSheet, Text, TextInput, View } from "react-native";
import PaintView from "@/components/PaintView";
import { Button, ErrorText, Field, Info, Loading } from "@/components/ui";
import { call, num, PHOTO_MAX_BYTES, type Opt, type StepProps } from "@/lib/listing";
import { formatKm, formatPrice, photoUrl } from "@/lib/format";
import { supabase } from "@/lib/supabase";
import { useTheme } from "@/lib/theme";
import { Check, H2, Nav, Sub, digits } from "./common";

// ---------- 5) Donanım ve özellikler (isteğe bağlı) ----------
type Group = { id: number; name: string; items: { id: number; name: string }[] };

export function StepFeatures({ d, patch, next, back }: StepProps) {
  const t = useTheme();
  const [groups, setGroups] = useState<Group[] | null>(null);
  const [sel, setSel] = useState<Set<number>>(new Set(d.featureIds));
  const [open, setOpen] = useState<Record<number, boolean>>({});
  const [tpl, setTpl] = useState<number[] | null>(null);
  const [auto, setAuto] = useState<Set<number>>(new Set());
  const [note, setNote] = useState("");
  const [busy, setBusy] = useState(false); const [err, setErr] = useState("");

  useEffect(() => { void call<Group[]>("list_features", { p_vehicle_type: d.vehicleType }).then((r) => setGroups(r.data ?? [])); }, [d.vehicleType]);
  useEffect(() => {
    setTpl(null);
    if (!d.modelId || !d.subModelName.trim()) return;
    void call<{ found: boolean; feature_ids: number[] }>("get_feature_template", { p_model: d.modelId, p_sub_model: d.subModelName, p_year: d.modelYear })
      .then((r) => setTpl(r.data?.found ? r.data.feature_ids : null));
  }, [d.modelId, d.subModelName, d.modelYear]);

  const visible = new Set((groups ?? []).flatMap((g) => g.items.map((i) => i.id)));
  const tplIds = (tpl ?? []).filter((id) => visible.has(id));

  const toggle = (id: number) => {
    setSel((o) => { const n = new Set(o); if (n.has(id)) n.delete(id); else n.add(id); return n; });
    setAuto((o) => { if (!o.has(id)) return o; const n = new Set(o); n.delete(id); return n; });
  };
  const setGroup = (g: Group, on: boolean) => {
    setSel((o) => { const n = new Set(o); g.items.forEach((i) => (on ? n.add(i.id) : n.delete(i.id))); return n; });
    setAuto((o) => { const n = new Set(o); g.items.forEach((i) => n.delete(i.id)); return n; });
  };
  function applyTemplate() {
    const added = tplIds.filter((id) => !sel.has(id));
    setSel((o) => { const n = new Set(o); tplIds.forEach((id) => n.add(id)); return n; });
    setAuto((o) => { const n = new Set(o); added.forEach((id) => n.add(id)); return n; });
    setNote(added.length > 0
      ? `${added.length} donanım otomatik işaretlendi. Lütfen aracını kontrol et: fazla olanları kaldır, eksik olanları ekle.`
      : "Şablondaki tüm donanımlar zaten işaretli.");
  }
  async function save() {
    setErr(""); setBusy(true);
    const ids = Array.from(sel);
    const { error } = await call("set_listing_features", { p_id: d.id, p_ids: ids });
    setBusy(false);
    if (error) return setErr(error);
    patch({ featureIds: ids });
    next();
  }

  return (
    <View>
      <H2>Donanım ve özellikler</H2>
      <Sub>Aracında olanları işaretle. Bu adım isteğe bağlı, istersen boş geçebilirsin.</Sub>
      {err ? <ErrorText>{err}</ErrorText> : null}
      {tpl && tplIds.length > 0 ? (
        <View style={s.auto}>
          <Text style={s.autoTxt}>
            <Text style={{ fontWeight: "800" }}>{[d.brand, d.model, d.subModelName].filter(Boolean).join(" ")}</Text> için standart donanım listesi hazır ({tplIds.length} madde). İlan verenin beyanı esastır; işaretlenenleri aracınla karşılaştırıp düzeltmen gerekir.
          </Text>
          <Button title="Donanımı otomatik işaretle" onPress={applyTemplate} />
        </View>
      ) : null}
      {note ? <Info>{note}</Info> : null}
      {!groups ? <Loading /> : groups.map((g, i) => {
        const n = g.items.filter((x) => sel.has(x.id)).length;
        const isOpen = open[g.id] ?? i === 0;
        return (
          <View key={g.id} style={s.grp}>
            <Pressable accessibilityRole="button" onPress={() => setOpen({ ...open, [g.id]: !isOpen })} style={s.grpHead}>
              <Text style={[s.grpName, { color: t.navy }]}>{g.name}{n > 0 ? `  ·  ${n} seçili` : ""}</Text>
              <Text style={{ color: t.navy, fontSize: 16 }}>{isOpen ? "▴" : "▾"}</Text>
            </Pressable>
            {isOpen ? (
              <View style={{ paddingHorizontal: 12, paddingBottom: 8 }}>
                <View style={s.tools}>
                  <Text style={[s.tool, { color: t.navy }]} onPress={() => setGroup(g, true)}>Hepsini seç</Text>
                  <Text style={[s.tool, { color: t.navy }]} onPress={() => setGroup(g, false)}>Temizle</Text>
                </View>
                {g.items.map((x) => (
                  <Check key={x.id} on={sel.has(x.id)} onPress={() => toggle(x.id)}>{x.name}{auto.has(x.id) ? "  (otomatik)" : ""}</Check>
                ))}
              </View>
            ) : null}
          </View>
        );
      })}
      <Text style={s.total}>Toplam {sel.size} donanım seçili.</Text>
      <Nav busy={busy} back={back} onNext={save} />
    </View>
  );
}

// ---------- 6) Fotoğraflar ----------
const EXT: Record<string, string> = { "image/jpeg": "jpg", "image/png": "png", "image/webp": "webp" };

export function StepPhotos({ d, settings, patch, next, back }: StepProps) {
  const t = useTheme();
  const min = num(settings, "listing.min_photos", 5);
  const max = num(settings, "listing.max_photos", 40);
  const [busy, setBusy] = useState(false); const [err, setErr] = useState("");

  async function upload(assets: ImagePicker.ImagePickerAsset[]) {
    if (!assets.length) return;
    setErr("");
    if (d.photos.length + assets.length > max) return setErr(`En fazla ${max} fotoğraf ekleyebilirsin.`);
    setBusy(true);
    const { data: u } = await supabase.auth.getUser();
    if (!u.user) { setBusy(false); return setErr("Oturumun kapanmış. Tekrar giriş yap."); }
    let photos = [...d.photos];
    for (const a of assets) {
      const type = a.mimeType && EXT[a.mimeType] ? a.mimeType : "image/jpeg";
      if (a.fileSize && a.fileSize > PHOTO_MAX_BYTES) { setErr("Bir fotoğraf 8 MB'dan büyük, yüklenmedi."); continue; }
      try {
        const buf = await (await fetch(a.uri)).arrayBuffer();
        if (buf.byteLength > PHOTO_MAX_BYTES) { setErr("Bir fotoğraf 8 MB'dan büyük, yüklenmedi."); continue; }
        const path = `${u.user.id}/${d.id}/${Date.now()}-${Math.random().toString(36).slice(2, 8)}.${EXT[type]}`;
        const up = await supabase.storage.from("listing-photos").upload(path, buf, { contentType: type, upsert: false });
        if (up.error) { setErr("Bir fotoğraf yüklenemedi. Tekrar dene."); break; }
        const { error } = await call("add_listing_photo", { p_id: d.id, p_path: path, p_order: photos.length + 1 });
        if (error) { setErr(error); break; }
        photos = [...photos, { path }];
        patch({ photos });
      } catch {
        setErr("Bir fotoğraf yüklenemedi. Bağlantını kontrol edip tekrar dene.");
        break;
      }
    }
    const { data: ph } = await call<{ id: string; file_path: string }[]>("list_listing_photos", { p_id: d.id });
    if (ph) patch({ photos: ph.map((p) => ({ id: p.id, path: p.file_path })) });
    setBusy(false);
  }

  async function pickGallery() {
    const r = await ImagePicker.launchImageLibraryAsync({
      mediaTypes: ["images"], allowsMultipleSelection: true, selectionLimit: Math.max(1, max - d.photos.length), quality: 0.85,
    });
    if (!r.canceled) await upload(r.assets);
  }
  async function pickCamera() {
    const perm = await ImagePicker.requestCameraPermissionsAsync();
    if (!perm.granted) return setErr("Kamera izni verilmedi. Telefon ayarlarından izin verebilirsin.");
    const r = await ImagePicker.launchCameraAsync({ mediaTypes: ["images"], quality: 0.85 });
    if (!r.canceled) await upload(r.assets);
  }
  async function remove(id?: string) {
    if (!id) return;
    setErr("");
    const { error } = await call("remove_listing_photo", { p_photo: id });
    if (error) return setErr(error);
    patch({ photos: d.photos.filter((p) => p.id !== id) });
  }
  function go() {
    if (d.photos.length < min) return setErr(`En az ${min} fotoğraf gerekli. Şu an ${d.photos.length} fotoğraf var.`);
    next();
  }

  return (
    <View>
      <H2>Fotoğraflar</H2>
      <Sub>En az {min}, en çok {max} fotoğraf. İlk fotoğraf kapak olur. Plaka yalnızca fotoğrafta görünür, bunu bilerek yükle.</Sub>
      {err ? <ErrorText>{err}</ErrorText> : null}
      <View style={{ flexDirection: "row", gap: 10 }}>
        <View style={{ flex: 1 }}><Button title="Galeriden seç" kind="outline" onPress={() => void pickGallery()} disabled={busy} /></View>
        <View style={{ flex: 1 }}><Button title="Fotoğraf çek" kind="outline" onPress={() => void pickCamera()} disabled={busy} /></View>
      </View>
      {busy ? <Text style={s.busy}>Yükleniyor… (ekranı kapatma)</Text> : null}
      <View style={s.grid}>
        {d.photos.map((p, i) => {
          const uri = photoUrl(p.path);
          return (
            <View key={p.path} style={s.ph}>
              {uri ? <Image source={{ uri }} style={s.phImg} resizeMode="cover" /> : null}
              {i === 0 ? <Text style={[s.cov, { backgroundColor: t.accent }]}>KAPAK</Text> : null}
              <Pressable accessibilityRole="button" accessibilityLabel={`Fotoğraf ${i + 1} sil`} onPress={() => void remove(p.id)} disabled={!p.id} style={s.del}>
                <Text style={{ color: "#fff", fontSize: 16, fontWeight: "800" }}>×</Text>
              </Pressable>
            </View>
          );
        })}
      </View>
      <Text style={s.total}>{d.photos.length} / {min} (en az)</Text>
      <Nav back={back} onNext={go} disabled={busy} />
    </View>
  );
}

// ---------- 7) Fiyat ve açıklama ----------
type Suggest = { available: boolean; suggested?: number; low?: number; high?: number };

export function StepPrice({ d, patch, next, back }: StepProps) {
  const auction = d.kind === "auction";
  const [title, setTitle] = useState(d.title || [d.brand, d.model, d.subModelName, d.modelYear].filter(Boolean).join(" "));
  const [price, setPrice] = useState(d.price ? String(Math.round(Number(d.price))) : "");
  const [desc, setDesc] = useState(d.description);
  const [warranty, setWarranty] = useState(d.warranty);
  const [swap, setSwap] = useState(d.swapOk);
  const [first, setFirst] = useState(d.firstOwner);
  const [sug, setSug] = useState<Suggest | null>(null);
  const [busy, setBusy] = useState(false); const [err, setErr] = useState("");

  useEffect(() => { if (auction) void call<Suggest>("suggest_opening_price", { p_listing: d.id }).then((r) => setSug(r.data)); }, [d.id, auction]);

  async function save() {
    setErr("");
    const p = Number(price);
    if (title.trim().length < 5) return setErr("Başlık en az 5 karakter olmalı.");
    if (!Number.isFinite(p) || p <= 0) return setErr(auction ? "Açılış fiyatını yaz." : "Fiyatı yaz.");
    if (desc.trim().length < 20) return setErr("Açıklama en az 20 karakter olmalı.");
    setBusy(true);
    const { error } = await call("update_listing_draft", {
      p_id: d.id, p_data: { title: title.trim(), price: p, description: desc.trim(), warranty, swap_ok: swap, first_owner: first },
    });
    setBusy(false);
    if (error) return setErr(error);
    patch({ title: title.trim(), price: String(p), description: desc.trim(), warranty, swapOk: swap, firstOwner: first });
    next();
  }
  return (
    <View>
      <H2>{auction ? "Açılış fiyatı ve açıklama" : "Fiyat ve açıklama"}</H2>
      {err ? <ErrorText>{err}</ErrorText> : null}
      <Field label="İlan başlığı" value={title} maxLength={100} onChangeText={setTitle} autoCapitalize="sentences" />
      <Field label={auction ? "Açılış fiyatı (₺)" : "Fiyat (₺)"} value={price} onChangeText={(x) => setPrice(digits(x, 10))} keyboardType="number-pad"
        hint={auction ? "Açık artırma bu fiyattan başlar. Teklifler sabit tutarla artar." : undefined} />
      {auction && sug ? (
        <View style={s.sug}>
          {sug.available && sug.suggested ? (
            <>
              <Text style={s.sugTxt}>Benzer satılmış araçlara göre öneri: <Text style={{ fontWeight: "800" }}>{formatPrice(sug.suggested)}</Text> ({formatPrice(sug.low ?? 0)} – {formatPrice(sug.high ?? 0)})</Text>
              <Button title="Öneriyi kullan" kind="outline" onPress={() => setPrice(String(sug.suggested))} />
            </>
          ) : <Text style={s.sugTxt}>Bu araç için henüz yeterli satış verisi yok, öneri gösterilemiyor.</Text>}
        </View>
      ) : null}
      <View style={{ marginBottom: 6 }}>
        <Text style={s.lbl}>Açıklama</Text>
        <TextInput value={desc} onChangeText={setDesc} maxLength={4000} multiline textAlignVertical="top" placeholderTextColor="#8A8F98"
          style={s.area} placeholder="Aracın bakımı, değişen ve boyalı parçalar, ekstra donanım…" />
        <Text style={s.hintTxt}>En az 20 karakter.</Text>
      </View>
      <Check on={first} onPress={() => setFirst(!first)}>İlk sahibiyim</Check>
      <Check on={warranty} onPress={() => setWarranty(!warranty)}>Garantisi devam ediyor</Check>
      <Check on={swap} onPress={() => setSwap(!swap)}>Takas olur</Check>
      <Nav busy={busy} back={back} onNext={save} />
    </View>
  );
}

// ---------- 8) Önizleme ve gönder ----------
type Loaded = { city: string | null; district: string | null; paint_parts: Record<string, string>; features?: { id: number; name: string; group: string }[] };
const TRAMER: Record<string, string> = { none: "Yok", unknown: "Bilinmiyor" };

function Row({ label, value, edit, goto }: { label: string; value: string | null | undefined; edit?: number; goto: (n: number) => void }) {
  const t = useTheme();
  const miss = !value || value === "-";
  return (
    <View style={s.row}>
      <Text style={s.rowL}>{label}</Text>
      <Text style={[s.rowV, miss && { color: "#B42318" }]}>{miss ? "Eksik" : value}</Text>
      {edit && miss ? <Text style={[s.rowE, { color: t.navy }]} onPress={() => goto(edit)}>Tamamla</Text> : null}
    </View>
  );
}

export function StepReview({ d, settings, goto, back }: StepProps) {
  const t = useTheme();
  const auction = d.kind === "auction";
  const fee = num(settings, "auction.listing_fee", 0);
  const minPhotos = num(settings, "listing.min_photos", 5);
  const [loaded, setLoaded] = useState<Loaded | null>(null);
  const [labels, setLabels] = useState<Record<string, Opt[]>>({});
  const [ok, setOk] = useState(false);
  const [busy, setBusy] = useState(false); const [err, setErr] = useState("");
  const [needContact, setNeedContact] = useState(false);
  const [contactOk, setContactOk] = useState(false);
  const [result, setResult] = useState<string | null>(null);

  useEffect(() => {
    void (async () => {
      const groups = ["fuel", "gear", "body", "color"];
      const [l, ...opts] = await Promise.all([call<Loaded>("get_listing", { p_id: d.id }), ...groups.map((g) => call<Opt[]>("list_options", { p_group: g }))]);
      setLabels(Object.fromEntries(groups.map((g, i) => [g, opts[i].data ?? []])));
      setLoaded(l.data);
    })();
  }, [d.id]);

  const lab = (g: string, code: string) => (code ? (labels[g] ?? []).find((o) => o.code === code)?.label ?? code : null);
  const featuresByGroup = useMemo(() => {
    const out: { group: string; items: string[] }[] = [];
    for (const f of loaded?.features ?? []) {
      const g = out.find((x) => x.group === f.group);
      if (g) g.items.push(f.name); else out.push({ group: f.group, items: [f.name] });
    }
    return out;
  }, [loaded]);

  const missing: string[] = [];
  if (!d.plateVerified) missing.push("Plaka doğrulanmadı");
  if (d.title.trim().length < 5) missing.push("Başlık");
  if (!d.price) missing.push("Fiyat");
  if (d.description.trim().length < 20) missing.push("Açıklama");
  if (!d.cityId || !d.districtId) missing.push("İl ve ilçe");
  if (!d.km || !d.fuel || !d.gear || !d.body || !d.color) missing.push("Araç bilgileri");
  if (!d.tramerStatus || (d.tramerStatus === "yes" && !d.tramerAmount)) missing.push("Tramer");
  if (!d.paintSaved) missing.push("Boya ve değişen durumu");
  if (d.photos.length < minPhotos) missing.push(`Fotoğraf (en az ${minPhotos})`);

  async function submit() {
    setErr("");
    if (missing.length) return setErr("Eksik bilgiler var: " + missing.join(", ") + ".");
    if (!ok) return setErr("Bilgilerin doğru olduğunu onayla.");
    if (needContact && !contactOk) return setErr("İletişim bilgilerinin ilanda yayınlanmasını kabul etmelisin.");
    setBusy(true);
    if (needContact) await call("accept_listing_contact", { p_id: d.id });
    const { data: st, error } = await call<string>("submit_listing", { p_id: d.id });
    setBusy(false);
    if (error) {
      if (error.includes("İletişim bilgilerinin")) setNeedContact(true);
      return setErr(error);
    }
    setResult(String(st));
  }

  if (result) {
    return (
      <View>
        <H2>{result === "live" ? "İlanın yayında" : "İlanın onaya gönderildi"}</H2>
        <Info>{result === "live" ? "İlanın yayına alındı." : "İlanın yönetici onayına gönderildi. Onaylanınca yayına girer."}</Info>
        <Button title="Anasayfaya dön" onPress={() => router.replace("/")} />
      </View>
    );
  }
  if (!loaded) return <Loading />;
  const tramer = d.tramerStatus === "yes" ? (d.tramerAmount ? `Var, ${formatPrice(Number(d.tramerAmount))}` : null) : d.tramerStatus ? TRAMER[d.tramerStatus] : null;
  return (
    <View>
      <H2>İlan önizlemesi</H2>
      <Sub>Kırmızı "Eksik" yazan yerler tamamlanmalı; yanındaki bağlantıyla ilgili adıma gidebilirsin.</Sub>
      {missing.length > 0 ? <ErrorText>Göndermeden önce tamamlanacaklar: {missing.join(", ")}.</ErrorText> : null}
      {err ? <ErrorText>{err}</ErrorText> : null}
      <View style={s.box}>
        <Text style={s.title}>{d.title || "(Başlık yok)"}</Text>
        <Row label={auction ? "Açılış fiyatı" : "Fiyat"} value={d.price ? formatPrice(Number(d.price)) : null} edit={7} goto={goto} />
        <Row label="Konum" value={[loaded.city, loaded.district].filter(Boolean).join(" / ")} edit={3} goto={goto} />
        <Row label="Marka / model" value={[d.brand, d.model].filter(Boolean).join(" ")} edit={1} goto={goto} />
        <Row label="Alt model / paket" value={d.subModelName || "-"} goto={goto} />
        <Row label="Model yılı" value={d.modelYear ? String(d.modelYear) : null} edit={1} goto={goto} />
        <Row label="Kilometre" value={d.km ? formatKm(Number(d.km)) : null} edit={2} goto={goto} />
        <Row label="Yakıt" value={lab("fuel", d.fuel)} edit={2} goto={goto} />
        <Row label="Vites" value={lab("gear", d.gear)} edit={2} goto={goto} />
        <Row label="Kasa tipi" value={lab("body", d.body)} edit={2} goto={goto} />
        <Row label="Renk" value={lab("color", d.color)} edit={2} goto={goto} />
        <Row label="Tramer" value={tramer} edit={4} goto={goto} />
        <Row label="Fotoğraf" value={d.photos.length >= minPhotos ? `${d.photos.length} adet` : null} edit={6} goto={goto} />
      </View>
      {d.photos.length > 0 ? (
        <View style={s.grid}>
          {d.photos.slice(0, 6).map((p) => { const u = photoUrl(p.path); return u ? <Image key={p.path} source={{ uri: u }} style={s.thumb} resizeMode="cover" /> : null; })}
        </View>
      ) : null}
      {d.paintSaved ? <View style={s.box}><Text style={s.sec}>Boya ve değişen</Text><PaintView parts={loaded.paint_parts} /></View> : null}
      {featuresByGroup.length > 0 ? (
        <View style={s.box}>
          <Text style={s.sec}>Donanım ve özellikler</Text>
          {featuresByGroup.map((g) => <Text key={g.group} style={s.feat}><Text style={{ fontWeight: "800" }}>{g.group}: </Text>{g.items.join(", ")}</Text>)}
        </View>
      ) : null}
      <View style={s.box}>
        <Text style={s.sec}>Açıklama</Text>
        <Text style={{ fontSize: 15, color: "#111" }}>{d.description || "-"}</Text>
        {[d.firstOwner && "İlk sahibi", d.warranty && "Garantisi devam ediyor", d.swapOk && "Takas olur"].filter(Boolean).map((f) => (
          <Text key={String(f)} style={{ fontSize: 14, color: "#374151", marginTop: 4 }}>• {f}</Text>
        ))}
      </View>
      {needContact ? (
        <Check on={contactOk} onPress={() => setContactOk(!contactOk)}>
          {String(settings["text.listing_contact_consent"] ?? "İletişim bilgilerimin ilan altında yayınlanmasını kabul ediyorum.")}
        </Check>
      ) : null}
      <View style={[s.fee, { backgroundColor: t.hero_bg }]}>
        <Text style={{ fontSize: 14, color: "#111" }}>
          {auction ? (fee > 0 ? `İlan ücreti ${formatPrice(fee)} cüzdanından düşülür. Paket hakkın varsa ücret alınmaz.` : "Bu ilan için ilan ücreti yok.") : "Ücretsiz ilan hakkından 1 hak kullanılır."}
          {"\n"}İlan gönderildikten sonra düzenlenemez.
        </Text>
      </View>
      <Check on={ok} onPress={() => setOk(!ok)}>Girdiğim bilgilerin doğru olduğunu onaylıyorum.</Check>
      <Nav back={back} onNext={() => void submit()} busy={busy} label="İlanı gönder" disabled={missing.length > 0} />
    </View>
  );
}

const s = StyleSheet.create({
  auto: { backgroundColor: "#FFF7CF", borderRadius: 12, padding: 12, marginBottom: 12 },
  autoTxt: { fontSize: 14, color: "#111", marginBottom: 4 },
  grp: { borderWidth: 1, borderColor: "#E5E7EB", borderRadius: 12, backgroundColor: "#fff", marginBottom: 8, overflow: "hidden" },
  grpHead: { flexDirection: "row", alignItems: "center", justifyContent: "space-between", padding: 14 },
  grpName: { flex: 1, fontSize: 16, fontWeight: "800" },
  tools: { flexDirection: "row", gap: 18, paddingVertical: 4 },
  tool: { fontSize: 14, fontWeight: "700", paddingVertical: 4 },
  total: { fontSize: 14, color: "#6B7280", marginVertical: 8 },
  busy: { fontSize: 14, color: "#6B7280", marginTop: 8 },
  grid: { flexDirection: "row", flexWrap: "wrap", gap: 8, marginTop: 12 },
  ph: { width: "31%", aspectRatio: 1, borderRadius: 10, overflow: "hidden", backgroundColor: "#E5E7EB" },
  phImg: { width: "100%", height: "100%" },
  cov: { position: "absolute", left: 4, top: 4, fontSize: 10, fontWeight: "800", color: "#111", paddingHorizontal: 6, paddingVertical: 2, borderRadius: 4, overflow: "hidden" },
  del: { position: "absolute", right: 4, top: 4, width: 26, height: 26, borderRadius: 13, backgroundColor: "rgba(0,0,0,0.6)", alignItems: "center", justifyContent: "center" },
  thumb: { width: "31%", aspectRatio: 1, borderRadius: 8 },
  sug: { backgroundColor: "#F3F4F6", borderRadius: 12, padding: 12, marginBottom: 12 },
  sugTxt: { fontSize: 14, color: "#374151" },
  lbl: { fontSize: 14, fontWeight: "600", color: "#14295A", marginBottom: 4 },
  area: { borderWidth: 1, borderColor: "#C9CDD4", borderRadius: 10, paddingHorizontal: 12, paddingVertical: 11, fontSize: 16, backgroundColor: "#fff", color: "#111", minHeight: 130 },
  hintTxt: { fontSize: 12, color: "#6B7280", marginTop: 4 },
  box: { backgroundColor: "#fff", borderRadius: 14, borderWidth: 1, borderColor: "#E5E7EB", padding: 14, marginBottom: 12 },
  title: { fontSize: 18, fontWeight: "800", color: "#111", marginBottom: 8 },
  sec: { fontSize: 16, fontWeight: "800", color: "#14295A", marginBottom: 8 },
  row: { flexDirection: "row", alignItems: "center", paddingVertical: 6, borderBottomWidth: 1, borderBottomColor: "#F0F1F4" },
  rowL: { width: "38%", fontSize: 14, color: "#6B7280" },
  rowV: { flex: 1, fontSize: 15, fontWeight: "600", color: "#111" },
  rowE: { fontSize: 14, fontWeight: "800", paddingLeft: 8 },
  feat: { fontSize: 14, color: "#374151", marginBottom: 4 },
  fee: { borderRadius: 12, padding: 12, marginVertical: 10 },
});
