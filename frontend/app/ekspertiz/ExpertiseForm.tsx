"use client";
import { useEffect, useMemo, useState, type FormEvent } from "react";
import { LegalChecks, useLegal } from "@/components/LegalConsent";
import Link from "next/link";
import { createBrowserSupabase } from "@/lib/supabase/client";
import { rpc, type Named } from "@/lib/listing/api";
import { formatPrice } from "@/lib/format";
import { inTurkey, PlacePicker } from "@/components/PlacePicker";

type Pkg = { id: string; name: string; description: string; price: number; is_default: boolean; items?: { group: string; name: string }[] };
type Dealer = { id: string; kind: string; name: string; city_id: number; city: string; district: string | null; address: string | null; phone: string | null };
type Profile = { full_name: string | null; phone: string | null; email: string };
type Slot = { at: string; free: boolean };
type Mode = "valet" | "self";

const TZ = "Europe/Istanbul";
const dayStr = (d: Date) => d.toLocaleDateString("sv-SE", { timeZone: TZ }); // YYYY-MM-DD (İstanbul günü)
const hourStr = (iso: string) => new Date(iso).toLocaleTimeString("tr-TR", { timeZone: TZ, hour: "2-digit", minute: "2-digit" });

const onlyDigits = (s: string) => s.replace(/[^0-9+]/g, "");
const phoneOk = (s: string) => /^\+?[0-9]{10,13}$/.test(onlyDigits(s));

// Ekspertiz talep formu: araç, araç sahibi, bulunduğu yer, bayi, paket, talep edenin iletişimi, ödeme (cüzdan)
export default function ExpertiseForm() {
  const sb = useMemo(() => createBrowserSupabase(), []);
  const [signed, setSigned] = useState<boolean | null>(null);
  const [prof, setProf] = useState<Profile | null>(null);
  const [wallet, setWallet] = useState<number | null>(null);

  const [brands, setBrands] = useState<Named[]>([]);
  const [models, setModels] = useState<Named[]>([]);
  const [cities, setCities] = useState<Named[]>([]);
  const [districts, setDistricts] = useState<Named[]>([]);
  const [pkgs, setPkgs] = useState<Pkg[]>([]);
  const [dealers, setDealers] = useState<Dealer[] | null>(null);

  const [brand, setBrand] = useState(""); const [model, setModel] = useState("");
  const [year, setYear] = useState(""); const [km, setKm] = useState(""); const [plate, setPlate] = useState("");
  const [ownerName, setOwnerName] = useState(""); const [ownerPhone, setOwnerPhone] = useState("");
  const [city, setCity] = useState(""); const [district, setDistrict] = useState(""); const [address, setAddress] = useState("");
  const [lat, setLat] = useState<number | null>(null); const [lng, setLng] = useState<number | null>(null);
  const [dealer, setDealer] = useState(""); const [pkg, setPkg] = useState("");
  const [rName, setRName] = useState(""); const [rPhone, setRPhone] = useState(""); const [note, setNote] = useState("");
  const [sameAsMe, setSameAsMe] = useState(false);
  const [total, setTotal] = useState<number | null>(null);
  const [cfg, setCfg] = useState<Record<string, unknown>>({});
  const [mode, setMode] = useState<Mode>("valet");
  const [day, setDay] = useState(""); const [slots, setSlots] = useState<Slot[] | null>(null); const [slot, setSlot] = useState("");
  const [ack, setAck] = useState(false);
  const legal = useLegal(sb, "expertise");
  const [busy, setBusy] = useState(false);
  const [err, setErr] = useState<string | null>(null);

  useEffect(() => {
    (async () => {
      const { data: s } = await sb.auth.getSession();
      if (!s.session) { setSigned(false); return; }
      setSigned(true);
      const [p, w, b, c, k, pub] = await Promise.all([
        sb.rpc("my_profile"), sb.rpc("wallet_summary"),
        rpc<Named[]>(sb, "list_brands", { p_vehicle_type: null }), rpc<Named[]>(sb, "list_cities"), rpc<Pkg[]>(sb, "list_expertise_packages"),
        sb.rpc("get_public_settings"),
      ]);
      setCfg((pub.data as Record<string, unknown> | null) ?? {});
      const pr = p.data as Profile | null;
      if (pr) { setProf(pr); setRName(pr.full_name ?? ""); setRPhone(pr.phone ?? ""); }
      const av = (w.data as { available?: number } | null)?.available;
      setWallet(typeof av === "number" ? av : null);
      setBrands(b.data ?? []); setCities(c.data ?? []);
      const list = k.data ?? [];
      setPkgs(list); setPkg(list.find((x) => x.is_default)?.id ?? list[0]?.id ?? "");
    })();
  }, [sb]);

  useEffect(() => { setModel(""); setModels([]); if (brand) rpc<Named[]>(sb, "list_models", { p_brand: Number(brand), p_vehicle_type: null }).then((r) => setModels(r.data ?? [])); }, [sb, brand]);
  useEffect(() => { setDistrict(""); setDistricts([]); if (city) rpc<Named[]>(sb, "list_districts", { p_city: Number(city) }).then((r) => setDistricts(r.data ?? [])); }, [sb, city]);

  // Bayiler: önce aracın ilindeki, yoksa hizmet verilen tüm bayiler
  useEffect(() => {
    setDealer(""); setDealers(null);
    if (!city) return;
    (async () => {
      const near = await rpc<Dealer[]>(sb, "list_expertise_dealers", { p_city: Number(city), p_kind: null });
      let list = near.data ?? [];
      if (list.length === 0) list = (await rpc<Dealer[]>(sb, "list_expertise_dealers", { p_city: null, p_kind: null })).data ?? [];
      setDealers(list);
      if (list.length === 1) setDealer(list[0].id);
    })();
  }, [sb, city]);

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

  // Randevu saatleri
  useEffect(() => {
    setSlot(""); setSlots(null);
    if (mode !== "self" || !dealer || !day) return;
    rpc<Slot[]>(sb, "list_dealer_slots", { p_dealer: dealer, p_day: day }).then((r) => setSlots(r.data ?? []));
  }, [sb, mode, dealer, day]);

  // Hizmet bedeli
  useEffect(() => {
    setTotal(null);
    if (!dealer || !pkg || (mode === "valet" && !city)) return;
    sb.rpc("quote_expertise", { p_package: pkg, p_dealer: dealer, p_car_city: city ? Number(city) : dealerObj?.city_id, p_delivery: mode }).then((r) => {
      const t = (r.data as { total?: number } | null)?.total;
      setTotal(typeof t === "number" ? t : null);
    });
  }, [sb, dealer, city, pkg, mode]); // eslint-disable-line react-hooks/exhaustive-deps

  useEffect(() => { if (sameAsMe) { setOwnerName(rName); setOwnerPhone(rPhone); } }, [sameAsMe, rName, rPhone]);

  const loginHref = "/giris?next=%2Fekspertiz";
  if (signed === null) return <p>Yükleniyor…</p>;
  if (signed === false) {
    return (
      <div className="stack">
        <h1>Ekspertiz yaptır</h1>
        <section className="card card-wide">
          <p style={{ marginTop: 0 }}>Aracını bulunduğu yerden alıp ekspertizini yaptırıyoruz. Talep oluşturmak için giriş yapmalısın.</p>
          <Link href={loginHref} className="btn btn-p">Giriş yap</Link> <Link href="/uye-ol" className="btn btn-o">Üye ol</Link>
        </section>
      </div>
    );
  }

  const short = total != null && wallet != null && wallet < total;

  async function submit(e: FormEvent) {
    e.preventDefault(); setErr(null);
    const y = Number(year), k = Number(km);
    if (!brand || !model) return setErr("Aracın markasını ve modelini seç.");
    if (!(y >= 1950 && y <= new Date().getFullYear() + 1)) return setErr("Model yılı geçersiz.");
    if (!(k >= 0) || km === "") return setErr("Kilometreyi gir.");
    if (!/^[0-9]{2}\s?[A-Za-z]{1,3}\s?[0-9]{2,4}$/.test(plate.trim())) return setErr("Plaka geçersiz. Örnek: 34 ABC 123");
    if (ownerName.trim().length < 3 || !phoneOk(ownerPhone)) return setErr("Araç sahibinin adını ve telefonunu gir.");
    if (!city) return setErr("Aracın bulunduğu ili seç.");
    if (mode === "valet" && !district) return setErr("Aracın bulunduğu ilçeyi seç.");
    if (mode === "valet" && address.trim().length < 10) return setErr("Aracın bulunduğu açık adresi yaz (en az 10 karakter).");
    if (mode === "valet" && (lat == null || lng == null)) return setErr("Aracın bulunduğu yeri haritada işaretle.");
    if (mode === "valet" && lat != null && lng != null && !inTurkey(lat, lng)) return setErr("İşaretlenen nokta Türkiye dışında görünüyor. Pini düzelt.");
    if (!dealer) return setErr("Ekspertiz bayisini seç.");
    if (mode === "self" && !slot) return setErr("Randevu gününü ve saatini seç.");
    if (!ack) return setErr(mode === "self" ? "Aracı randevu saatinde araç sahibinin kendisinin getireceğini onaylamalısın." : "Vale ile taşıma koşullarını kabul etmelisin.");
    if (!pkg) return setErr("Ekspertiz paketini seç.");
    if (rName.trim().length < 3 || !phoneOk(rPhone)) return setErr("Talep eden kişinin adını ve telefonunu gir.");
    if (short) return setErr("Cüzdan bakiyen yetersiz. Önce bakiye yükle.");
    if (!legal.ok) return setErr("Metinleri kabul etmelisin.");
    setBusy(true);
    const lerr = await legal.accept();
    if (lerr) { setBusy(false); return setErr(lerr); }
    const { data, error } = await rpc<string>(sb, "create_expertise_request", {
      p_package: pkg, p_dealer: dealer, p_car_city: mode === "self" && dealerObj ? dealerObj.city_id : Number(city),
      p_car_district: mode === "valet" ? Number(district) : null, p_address: mode === "valet" ? address.trim() : "Bayide teslim",
      p_brand: Number(brand), p_model: Number(model), p_year: y, p_km: k, p_plate: plate.trim(),
      p_owner_name: ownerName.trim(), p_owner_phone: onlyDigits(ownerPhone),
      p_requester_name: rName.trim(), p_requester_phone: onlyDigits(rPhone), p_note: note.trim() || null,
      p_delivery: mode, p_appointment: mode === "self" ? slot : null, p_ack: ack,
    });
    setBusy(false);
    if (error || !data) return setErr(error ?? "Talep oluşturulamadı.");
    if (mode === "valet" && lat != null && lng != null) {
      // Talep açıldı; konum ayrı kaydedilir. Başarısız olursa talep yine de geçerlidir, yönetim adresi görür.
      await rpc(sb, "set_expertise_place", { p_request: data, p_lat: lat, p_lng: lng });
    }
    window.location.assign(`/hesabim/ekspertiz?id=${encodeURIComponent(data)}&yeni=1`);
  }

  return (
    <form className="stack" onSubmit={submit} noValidate>
      <h1>Ekspertiz yaptır</h1>
      <p className="sub" style={{ margin: 0 }}>Aracın ekspertizini bayimizde yaptırırsın. Kendi bayimizde araç sahibi aracı randevu saatinde getirir; istersen vale de aracı bulunduğu yerden alır. Talebini oluşturduktan sonra tüm süreci <strong>Hesabım › Ekspertiz taleplerim</strong> bölümünden takip edersin.</p>
      {err && <div className="alert alert-err" role="alert">{err}</div>}

      <section className="card card-wide">
        <h2>1. Araç bilgileri</h2>
        <div className="grid2">
          <div className="fld"><label htmlFor="eb">Marka</label>
            <select id="eb" value={brand} onChange={(e) => setBrand(e.target.value)}><option value="">Seç</option>{brands.map((b) => <option key={b.id} value={b.id}>{b.name}</option>)}</select></div>
          <div className="fld"><label htmlFor="em">Model</label>
            <select id="em" value={model} onChange={(e) => setModel(e.target.value)} disabled={!brand}><option value="">Seç</option>{models.map((b) => <option key={b.id} value={b.id}>{b.name}</option>)}</select></div>
          <div className="fld"><label htmlFor="ey">Model yılı</label><input id="ey" inputMode="numeric" value={year} onChange={(e) => setYear(e.target.value.replace(/\D/g, "").slice(0, 4))} placeholder="2018" /></div>
          <div className="fld"><label htmlFor="ek">Kilometre</label><input id="ek" inputMode="numeric" value={km} onChange={(e) => setKm(e.target.value.replace(/\D/g, "").slice(0, 7))} placeholder="85000" /></div>
          <div className="fld"><label htmlFor="ep">Plaka</label><input id="ep" value={plate} onChange={(e) => setPlate(e.target.value.toUpperCase().slice(0, 12))} placeholder="34 ABC 123" autoCapitalize="characters" />
            <small>Plaka sitede herkese gösterilmez; yalnızca ekspertiz için kullanılır.</small></div>
        </div>
      </section>

      <section className="card card-wide">
        <h2>2. Talep eden kişi (senin iletişim bilgilerin)</h2>
        <div className="grid2">
          <div className="fld"><label htmlFor="rn">Ad soyad</label><input id="rn" value={rName} onChange={(e) => setRName(e.target.value)} autoComplete="name" /></div>
          <div className="fld"><label htmlFor="rp">Telefon</label><input id="rp" type="tel" value={rPhone} onChange={(e) => setRPhone(e.target.value)} placeholder="05XX XXX XX XX" autoComplete="tel" /></div>
          <div className="fld"><label htmlFor="re">E-posta</label><input id="re" value={prof?.email ?? ""} readOnly /></div>
        </div>
      </section>

      <section className="card card-wide">
        <h2>3. Araç sahibi</h2>
        <label className="chk" style={{ marginBottom: 12 }}>
          <input type="checkbox" checked={sameAsMe} onChange={(e) => setSameAsMe(e.target.checked)} />
          <span>Araç sahibi benim</span>
        </label>
        <div className="grid2">
          <div className="fld"><label htmlFor="on">Araç sahibinin adı soyadı</label><input id="on" value={ownerName} onChange={(e) => setOwnerName(e.target.value)} readOnly={sameAsMe} /></div>
          <div className="fld"><label htmlFor="op">Araç sahibinin telefonu</label><input id="op" type="tel" value={ownerPhone} onChange={(e) => setOwnerPhone(e.target.value)} readOnly={sameAsMe} placeholder="05XX XXX XX XX" /></div>
        </div>
        <small style={{ color: "#5B5F66" }}>{mode === "self" ? "Randevu saatinde aracı bayiye bu kişi getirecek; bayi gerekirse onunla iletişime geçer." : "Vale aracı teslim alırken bu kişiyle iletişime geçer."}</small>
      </section>

      <section className="card card-wide">
        <h2>4. Aracın bulunduğu yer</h2>
        <div className="grid2">
          <div className="fld"><label htmlFor="ci">İl</label>
            <select id="ci" value={city} onChange={(e) => setCity(e.target.value)}><option value="">Seç</option>{cities.map((c) => <option key={c.id} value={c.id}>{c.name}</option>)}</select></div>
          {mode === "valet" && (
            <div className="fld"><label htmlFor="cd">İlçe</label>
              <select id="cd" value={district} onChange={(e) => setDistrict(e.target.value)} disabled={!city}><option value="">Seç</option>{districts.map((c) => <option key={c.id} value={c.id}>{c.name}</option>)}</select></div>
          )}
        </div>
        {mode === "valet" ? (
          <PlacePicker id="ad" address={address} onAddress={setAddress} lat={lat} lng={lng} onPoint={(a, b) => { setLat(a); setLng(b); }}
            hint={[districts.find((x) => String(x.id) === district)?.name, cities.find((c) => String(c.id) === city)?.name].filter(Boolean).join(", ")}
            addressLabel="Açık adres" addressHelp="Vale aracı bu adresten alır. Adres ve pin yalnızca ekspertiz sürecindeki yetkililere görünür." />
        ) : <p className="sub" style={{ margin: 0 }}>Araç sahibi aracı seçtiğin bayiye getireceği için araç adresi gerekmez.</p>}
      </section>

      <section className="card card-wide">
        <h2>5. Ekspertiz bayisi</h2>
        {!city ? <p className="sub" style={{ margin: 0 }}>Önce aracın bulunduğu ili seç.</p>
          : dealers === null ? <p style={{ margin: 0 }}>Bayiler yükleniyor…</p>
          : dealers.length === 0 ? <p className="alert alert-err" style={{ margin: 0 }}>Şu an ekspertiz hizmeti verilen bayi yok.</p>
          : (
            <div className="xp-list" role="radiogroup" aria-label="Bayi">
              {dealers.some((d) => d.city_id !== Number(city)) && <p className="sub" style={{ margin: "0 0 8px" }}>Aracın ilinde bayi yok; hizmet verilen bayiler listeleniyor.</p>}
              {dealers.map((d) => (
                <label key={d.id} className={"xp-opt" + (dealer === d.id ? " on" : "")}>
                  <input type="radio" name="dealer" checked={dealer === d.id} onChange={() => setDealer(d.id)} />
                  <span><strong>{d.name}</strong> · {d.city}{d.district ? `, ${d.district}` : ""}
                    {d.kind === "franchise" && d.address && <small>{d.address}{d.phone ? ` · ${d.phone}` : ""}</small>}</span>
                </label>
              ))}
            </div>
          )}
      </section>

      {dealerObj && (
        <section className="card card-wide">
          <h2>6. Aracın bayiye ulaşması</h2>
          {dealerObj.kind !== "franchise" ? (
            <p style={{ margin: "0 0 12px" }}>Bu anlaşmalı bayide aracı <strong>vale teslim alır</strong>, ekspertiz sonrası sana geri getirir.</p>
          ) : (
            <div className="xp-list" role="radiogroup" aria-label="Teslim yöntemi" style={{ marginBottom: 12 }}>
              {canSelf && (
                <label className={"xp-opt" + (mode === "self" ? " on" : "")}>
                  <input type="radio" name="mode" checked={mode === "self"} onChange={() => { setMode("self"); setAck(false); }} />
                  <span><strong>Araç sahibi aracı bayiye kendisi getirecek</strong><small>Randevu saatinde getirilir; vale ve mesafe ücreti yoktur.</small></span>
                </label>
              )}
              {canValet && (
                <label className={"xp-opt" + (mode === "valet" ? " on" : "")}>
                  <input type="radio" name="mode" checked={mode === "valet"} onChange={() => { setMode("valet"); setAck(false); }} />
                  <span><strong>Vale aracı bulunduğu yerden alsın</strong><small>Vale aracı alır, bayiye götürür ve geri teslim eder.</small></span>
                </label>
              )}
            </div>
          )}
          {mode === "self" && canSelf && (
            <>
              <div className="fld" style={{ maxWidth: 240 }}>
                <label htmlFor="rd">Randevu günü</label>
                <input id="rd" type="date" value={day} min={dayStr(new Date())} max={dayStr(new Date(Date.now() + maxDays * 86400000))} onChange={(e) => setDay(e.target.value)} />
              </div>
              {day && (slots === null ? <p className="sub">Saatler yükleniyor…</p> : (
                <div className="xp-slots" role="radiogroup" aria-label="Randevu saati">
                  {slots.map((t) => (
                    <button key={t.at} type="button" role="radio" aria-checked={slot === t.at} disabled={!t.free}
                      className={"xp-slot" + (slot === t.at ? " on" : "")} onClick={() => setSlot(t.at)}>{hourStr(t.at)}</button>
                  ))}
                  {slots.every((t) => !t.free) && <p className="sub" style={{ margin: 0 }}>Bu gün için uygun saat yok, başka bir gün seç.</p>}
                </div>
              ))}
              <label className="chk" style={{ marginTop: 12 }}>
                <input type="checkbox" checked={ack} onChange={(e) => setAck(e.target.checked)} />
                <span>Araç sahibi aracı seçtiğim randevu saatinde bayiye <strong>kendisi getirecek</strong> ve işlem bitince kendisi teslim alacak.</span>
              </label>
            </>
          )}
          {mode === "valet" && (
            <label className="chk" style={{ marginTop: 4 }}>
              <input type="checkbox" checked={ack} onChange={(e) => setAck(e.target.checked)} />
              <span>Aracın vale tarafından bayiye taşınmasını ve geri getirilmesini, taşıma koşullarını kabul ediyorum.</span>
            </label>
          )}
        </section>
      )}

      <section className="card card-wide">
        <h2>7. Ekspertiz paketi</h2>
        {pkgs.length === 0 ? <p style={{ margin: 0 }}>Paketler yükleniyor…</p> : (
          <div className="xp-board" role="radiogroup" aria-label="Paket">
            {pkgs.map((p) => {
              const groups = new Map<string, string[]>();
              (p.items ?? []).forEach((i) => groups.set(i.group, [...(groups.get(i.group) ?? []), i.name]));
              return (
                <div key={p.id} className={"xp-card" + (pkg === p.id ? " on" : "")} role="radio" aria-checked={pkg === p.id}>
                  <div className="xp-card-h">
                    {p.is_default && <span className="xp-tag">Standart</span>}
                    <h3>{p.name}</h3>
                    <div className="xp-price num">{formatPrice(p.price)}</div>
                    {p.description && <p className="xp-desc">{p.description}</p>}
                  </div>
                  <div className="xp-card-b">
                    {groups.size === 0 ? <p className="sub" style={{ margin: 0 }}>Paket içeriği yakında burada listelenecek.</p> :
                      [...groups].map(([g, names]) => (
                        <details key={g} className="xp-grp">
                          <summary><span>{g}</span><small>{names.length}</small></summary>
                          <ul>{names.map((n) => <li key={n}>{n}</li>)}</ul></details>))}
                  </div>
                  <button type="button" className={"btn " + (pkg === p.id ? "btn-p" : "btn-o")} onClick={() => setPkg(p.id)}>
                    {pkg === p.id ? "✓ Seçildi" : "Paketi seç"}</button>
                </div>);
            })}
          </div>
        )}
        <div className="fld" style={{ marginTop: 16 }}><label htmlFor="nt">Eklemek istediğin not (isteğe bağlı)</label>
          <textarea id="nt" rows={2} maxLength={500} value={note} onChange={(e) => setNote(e.target.value)} placeholder="Örn. araç sabah 10'dan sonra hazır" /></div>
      </section>

      <section className="card card-wide xp-sum">
        <h2>8. Özet ve ödeme</h2>
        <p style={{ margin: "0 0 6px" }}>Hizmet bedeli: <strong className="num">{total != null ? formatPrice(total) : "—"}</strong>
          {wallet != null && <span className="sub"> · Cüzdan bakiyen: {formatPrice(wallet)}</span>}</p>
        <p className="sub" style={{ margin: "0 0 12px" }}>Ücret talep oluşturulurken cüzdanından alınır. Araç teslim alınmadan iptal edersen tamamı iade edilir.</p>
        <LegalChecks h={legal} />
        {short && <p className="alert alert-err">Bakiyen yetersiz. <Link href="/cuzdan" className="lnk">Bakiye yükle →</Link></p>}
        <button type="submit" className="btn btn-p" disabled={busy || short || !legal.ok}>{busy ? "Gönderiliyor…" : "Talebi oluştur ve öde"}</button>
      </section>
    </form>
  );
}
