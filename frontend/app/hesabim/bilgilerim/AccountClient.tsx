"use client";
import Link from "next/link";
import { useCallback, useEffect, useState, type FormEvent } from "react";
import { createBrowserSupabase } from "@/lib/supabase/client";
import { normalizePhone } from "@/lib/auth/validate";
import { DocLink, LegalCheckbox } from "@/components/LegalModal";
import { rpc, type Named } from "@/lib/listing/api";

type Profile = {
  id: string; email: string; full_name: string | null; phone: string | null; phone_verified: boolean;
  account_type: "individual" | "corporate"; status: string; city_id: number | null; district_id: number | null;
  marketing: boolean; consents_ok: boolean; address?: string | null;
};
type Corporate = { status: string; company_name?: string; short_name?: string; decision_note?: string | null };

const corpText: Record<string, string> = {
  pending: "Başvurun inceleniyor. Onaylandığında e-posta ile haber vereceğiz.",
  approved: "Kurumsal üyeliğin aktif.",
  rejected: "Başvurun reddedildi.",
  suspended: "Kurumsal üyeliğin askıya alındı.",
};

export default function AccountClient() {
  const [state, setState] = useState<"loading" | "ready" | "error">("loading");
  const [profile, setProfile] = useState<Profile | null>(null);
  const [corp, setCorp] = useState<Corporate>({ status: "none" });
  const [fullName, setFullName] = useState("");
  const [phone, setPhone] = useState("");
  const [cities, setCities] = useState<Named[]>([]);
  const [districts, setDistricts] = useState<Named[]>([]);
  const [city, setCity] = useState("");
  const [district, setDistrict] = useState("");
  const [address, setAddress] = useState("");
  const [terms, setTerms] = useState(false);
  const [busy, setBusy] = useState(false);
  const [msg, setMsg] = useState<{ kind: "ok" | "err"; text: string } | null>(null);

  const load = useCallback(async () => {
    const sb = createBrowserSupabase();
    const { data: u } = await sb.auth.getUser();
    if (!u.user) {
      window.location.assign("/giris?next=/hesabim");
      return;
    }
    const [p, c] = await Promise.all([sb.rpc("my_profile"), sb.rpc("my_corporate")]);
    if (p.error || !p.data) return setState("error");
    const pr = p.data as Profile;
    setProfile(pr);
    setFullName(pr.full_name ?? "");
    setPhone(pr.phone ?? "");
    setCity(pr.city_id ? String(pr.city_id) : "");
    setDistrict(pr.district_id ? String(pr.district_id) : "");
    setAddress(pr.address ?? "");
    if (!c.error && c.data) setCorp(c.data as Corporate);
    setState("ready");
  }, []);

  useEffect(() => {
    void load();
  }, [load]);
  useEffect(() => { rpc<Named[]>(createBrowserSupabase(), "list_cities").then((r) => setCities(r.data ?? [])); }, []);
  useEffect(() => {
    setDistricts([]);
    if (city) rpc<Named[]>(createBrowserSupabase(), "list_districts", { p_city: Number(city) }).then((r) => setDistricts(r.data ?? []));
  }, [city]);

  async function saveProfile(e: FormEvent) {
    e.preventDefault();
    setMsg(null);
    if (!profile) return;
    if (fullName.trim().length < 3) return setMsg({ kind: "err", text: "Ad soyadını yaz." });
    if (!normalizePhone(phone)) return setMsg({ kind: "err", text: "Telefon numarası geçersiz. Örnek: 05XX XXX XX XX" });
    if (district && !city) return setMsg({ kind: "err", text: "Önce ili seç." });
    if (address.trim() && address.trim().length < 10) return setMsg({ kind: "err", text: "Açık adres en az 10 karakter olmalı (mahalle, sokak, bina no)." });
    setBusy(true);
    const { error } = await createBrowserSupabase().rpc("update_my_profile", {
      p_full_name: fullName.trim(), p_phone: phone,
      p_city_id: city ? Number(city) : null, p_district_id: district ? Number(district) : null, p_address: address.trim(),
    });
    setBusy(false);
    if (error) return setMsg({ kind: "err", text: error.message });
    setMsg({ kind: "ok", text: "Bilgilerin kaydedildi." });
    await load();
  }

  async function accept(marketing: boolean) {
    setBusy(true);
    setMsg(null);
    const { error } = await createBrowserSupabase().rpc("accept_consents", { p_marketing: marketing });
    setBusy(false);
    if (error) return setMsg({ kind: "err", text: error.message });
    await load();
  }

  if (state === "loading") return <div className="card card-wide"><p className="sub">Yükleniyor…</p></div>;
  if (state === "error" || !profile) {
    return <div className="card card-wide"><p className="alert alert-err">Hesap bilgilerin şu an alınamadı. Biraz sonra tekrar dene.</p></div>;
  }

  return (
    <div className="stack">
      <h1>Hesap bilgilerim</h1>

      {!profile.consents_ok && (
        <section className="card card-wide">
          <h2>Güncel sözleşmeyi onayla</h2>
          <p className="alert alert-info">Üyelik sözleşmesi ya da KVKK aydınlatma metni güncellendi. Devam etmek için onaylaman gerekiyor.</p>
          <LegalCheckbox docs={[{ code: "terms", title: "Üyelik sözleşmesi" }, { code: "kvkk", title: "KVKK aydınlatma metni" }]} checked={terms} onChange={setTerms}>
            {(open) => <><DocLink code="terms" open={open}>Üyelik sözleşmesini</DocLink> ve <DocLink code="kvkk" open={open}>KVKK aydınlatma metnini</DocLink> okudum, kabul ediyorum.</>}
          </LegalCheckbox>
          <button type="button" className="btn btn-p" disabled={!terms || busy} onClick={() => accept(profile.marketing)}>Onayla</button>
        </section>
      )}

      <section className="card card-wide">
        <h2>Kişisel bilgiler</h2>
        <form onSubmit={saveProfile} noValidate>
          <div className="fld">
            <label htmlFor="email">E-posta</label>
            <input id="email" value={profile.email} readOnly />
          </div>
          <div className="fld">
            <label htmlFor="fullName">Ad soyad</label>
            <input id="fullName" autoComplete="name" value={fullName} onChange={(e) => setFullName(e.target.value)} />
          </div>
          <div className="fld">
            <label htmlFor="phone">Telefon</label>
            <input id="phone" type="tel" inputMode="tel" autoComplete="tel" value={phone} onChange={(e) => setPhone(e.target.value)} />
            <small>
              {profile.phone_verified ? "Doğrulandı." : "Henüz doğrulanmadı. Doğrulama, ilan verirken ve masaya oturmadan önce istenecek."}
              {" "}Numarayı değiştirirsen doğrulama yeniden gerekir.
            </small>
          </div>
          <div className="grid2">
            <div className="fld">
              <label htmlFor="accCity">İl</label>
              <select id="accCity" value={city} onChange={(e) => { setCity(e.target.value); setDistrict(""); }}>
                <option value="">Seç</option>{cities.map((c) => <option key={c.id} value={c.id}>{c.name}</option>)}
              </select>
            </div>
            <div className="fld">
              <label htmlFor="accDistrict">İlçe</label>
              <select id="accDistrict" value={district} onChange={(e) => setDistrict(e.target.value)} disabled={!city}>
                <option value="">Seç</option>{districts.map((x) => <option key={x.id} value={x.id}>{x.name}</option>)}
              </select>
            </div>
          </div>
          <div className="fld">
            <label htmlFor="accAddress">Açık adres</label>
            <textarea id="accAddress" rows={3} maxLength={300} value={address} onChange={(e) => setAddress(e.target.value)} placeholder="Mahalle, cadde/sokak, bina no, daire" />
            <small>İsteğe bağlı. İlan verirken ve ekspertiz talebinde hazır gelir; başkalarına gösterilmez. Teklif listesinde yalnızca adın ve ilin görünür.</small>
          </div>
          {msg && <p className={msg.kind === "ok" ? "alert alert-ok" : "alert alert-err"} role={msg.kind === "ok" ? "status" : "alert"}>{msg.text}</p>}
          <button type="submit" className="btn btn-p" disabled={busy}>{busy ? "Kaydediliyor…" : "Kaydet"}</button>
        </form>
      </section>

      {profile.consents_ok && (
        <section className="card card-wide">
          <h2>İletişim tercihi</h2>
          <label className="chk">
            <input type="checkbox" checked={profile.marketing} disabled={busy} onChange={(e) => accept(e.target.checked)} />
            <span>Kampanya ve duyuru iletileri almak istiyorum.</span>
          </label>
        </section>
      )}

      <section className="card card-wide">
        <h2>Kurumsal üyelik</h2>
        {corp.status === "none" ? (
          <>
            <p className="sub" style={{ marginTop: 0 }}>Galeri ve firmalar için paket ve kurumsal rozet. Başvuruda vergi levhası ve EİDS yetki belgesi istenir; admin onayından sonra aktif olur.</p>
            <Link href="/kurumsal-basvuru" className="btn btn-n">Kurumsal başvuru yap</Link>
          </>
        ) : (
          <>
            <p className={corp.status === "approved" ? "alert alert-ok" : corp.status === "pending" ? "alert alert-info" : "alert alert-err"}>
              {corp.company_name ? <strong>{corp.company_name}: </strong> : null}
              {corpText[corp.status] ?? "Durum: " + corp.status}
              {corp.status === "rejected" && corp.decision_note ? ` Neden: ${corp.decision_note}` : ""}
            </p>
            {corp.status === "rejected" && <Link href="/kurumsal-basvuru" className="btn btn-n">Yeniden başvur</Link>}
          </>
        )}
      </section>
    </div>
  );
}
