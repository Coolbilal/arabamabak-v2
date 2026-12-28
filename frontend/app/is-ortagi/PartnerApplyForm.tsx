"use client";
import Link from "next/link";
import { useEffect, useState, type FormEvent } from "react";
import { createBrowserSupabase } from "@/lib/supabase/client";
import { rpc, type Named } from "@/lib/listing/api";
import { DocLink, LegalCheckbox } from "@/components/LegalModal";

const MAX_BYTES = 10 * 1024 * 1024;
const EXT: Record<string, string> = { "application/pdf": "pdf", "image/jpeg": "jpg", "image/png": "png" };
const ACCEPT = "application/pdf,image/jpeg,image/png";

function fileProblem(f: File | null, label: string, required = true): string | null {
  if (!f) return required ? `${label} dosyasını seç.` : null;
  if (!EXT[f.type]) return `${label}: yalnızca PDF, JPG veya PNG yüklenebilir.`;
  if (f.size > MAX_BYTES) return `${label}: dosya 10 MB'dan büyük olamaz.`;
  return null;
}

type Kind = "valet" | "dealer";

function FileField({ id, label, hint, file, onFile }: { id: string; label: string; hint?: string; file: File | null; onFile: (f: File | null) => void }) {
  return (
    <div className="fld">
      <label htmlFor={id}>{label}</label>
      <input id={id} type="file" accept={ACCEPT} onChange={(e) => onFile(e.target.files?.[0] ?? null)} />
      <small>{hint ?? "PDF, JPG veya PNG, en çok 10 MB."}{file ? ` Seçilen: ${file.name}` : ""}</small>
    </div>
  );
}

// Vale ve bayi başvuru formu. Üyelik gerekmez. Belgeler özel kovaya, rastgele klasöre yüklenir; kayıt api işleviyle yapılır.
export default function PartnerApplyForm({ kind }: { kind: Kind }) {
  const isValet = kind === "valet";
  const [cities, setCities] = useState<Named[]>([]);
  const [districts, setDistricts] = useState<Named[]>([]);
  const [city, setCity] = useState("");
  const [district, setDistrict] = useState("");
  const [name, setName] = useState("");        // vale: ad soyad, bayi: yetkili kişi
  const [phone, setPhone] = useState("");
  const [email, setEmail] = useState("");
  const [experience, setExperience] = useState("");
  // vale
  const [license, setLicense] = useState("B");
  const [recent, setRecent] = useState("");
  const [photo, setPhoto] = useState<File | null>(null);
  const [record, setRecord] = useState<File | null>(null);
  const [residence, setResidence] = useState<File | null>(null);
  const [cv, setCv] = useState<File | null>(null);
  // bayi
  const [company, setCompany] = useState("");
  const [taxOffice, setTaxOffice] = useState("");
  const [taxNo, setTaxNo] = useState("");
  const [address, setAddress] = useState("");
  const [taxFile, setTaxFile] = useState<File | null>(null);
  const [authFile, setAuthFile] = useState<File | null>(null);
  const [otherFile, setOtherFile] = useState<File | null>(null);
  const [kvkk, setKvkk] = useState(false);
  // Admin panelinden yüklenen başvuru metinleri (üyelik gerekmediği için kabul yalnızca burada işaretlenir)
  const [docs, setDocs] = useState<{ code: string; title: string }[]>([]);
  const [docOk, setDocOk] = useState<Record<string, boolean>>({});
  useEffect(() => {
    rpc<{ code: string; title: string; required: boolean }[]>(createBrowserSupabase(), "list_legal_documents", { p_place: "partner_apply" })
      .then((r) => setDocs((r.data ?? []).filter((x) => x.required)));
  }, []);
  const [busy, setBusy] = useState(false);
  const [err, setErr] = useState<string | null>(null);
  const [done, setDone] = useState(false);

  useEffect(() => {
    const sb = createBrowserSupabase();
    rpc<Named[]>(sb, "list_cities").then((r) => setCities(r.data ?? []));
  }, []);
  useEffect(() => {
    setDistrict(""); setDistricts([]);
    if (!city) return;
    const sb = createBrowserSupabase();
    rpc<Named[]>(sb, "list_districts", { p_city: Number(city) }).then((r) => setDistricts(r.data ?? []));
  }, [city]);

  async function onSubmit(e: FormEvent) {
    e.preventDefault();
    setErr(null);
    if (isValet) {
      if (name.trim().length < 5) return setErr("Ad ve soyadını yaz.");
      if (address.trim().length < 10) return setErr("Açık adresini yaz (en az 10 karakter).");
    } else {
      if (company.trim().length < 3) return setErr("Firma ünvanını yaz.");
      if (taxOffice.trim().length < 2) return setErr("Vergi dairesini yaz.");
      if (!/^[0-9]{10}$/.test(taxNo)) return setErr("Vergi numarası 10 haneli olmalı.");
      if (name.trim().length < 3) return setErr("Yetkili kişinin adını yaz.");
      if (address.trim().length < 10) return setErr("Açık adresi yaz (en az 10 karakter).");
    }
    if (!/^\+?[0-9]{10,13}$/.test(phone.replace(/[\s()-]/g, ""))) return setErr("Telefon numarasını başında 0 ile ya da +90 ile yaz (örn. 0532 123 45 67).");
    if (email.trim() && !/^\S+@\S+\.\S+$/.test(email.trim())) return setErr("E-posta adresi geçersiz.");
    if (!city) return setErr("İli seç.");
    if (experience.trim().length < 5) return setErr(isValet ? "Deneyimini kısaca yaz." : "Sektör deneyiminizi kısaca yazın.");
    const problems = isValet
      ? [fileProblem(photo, "Fotoğraf"), fileProblem(record, "Sicil kaydı"), fileProblem(residence, "İkametgah belgesi"), fileProblem(cv, "CV")]
      : [fileProblem(taxFile, "Vergi levhası"), fileProblem(authFile, "Yetki / imza belgesi", false), fileProblem(otherFile, "Diğer belge", false)];
    const p = problems.find(Boolean);
    if (p) return setErr(p);
    if (!kvkk) return setErr("Kişisel verilerin işlenmesini onaylamalısın.");
    if (docs.some((x) => !docOk[x.code])) return setErr("Başvuru metinlerini kabul etmelisin.");

    setBusy(true);
    const sb = createBrowserSupabase();
    const folder = crypto.randomUUID();
    const up = async (f: File, base: string): Promise<string | null> => {
      const path = `${folder}/${base}.${EXT[f.type]}`;
      const { error } = await sb.storage.from("partner-applications").upload(path, f, { contentType: f.type, upsert: false });
      return error ? null : path;
    };
    let result: { error: string | null };
    if (isValet) {
      const paths = [await up(photo!, "foto"), await up(record!, "sicil"), await up(residence!, "ikametgah"), await up(cv!, "cv")];
      if (paths.some((x) => !x)) { setBusy(false); return setErr("Belgeler yüklenemedi. Başvuru şu an kapalı olabilir ya da dosya türü/boyutu uygun değil; kontrol edip tekrar dene."); }
      result = await rpc(sb, "submit_valet_application", {
        p_full_name: name.trim(), p_phone: phone, p_email: email.trim() || null, p_city: Number(city),
        p_district: district ? Number(district) : null, p_license: license, p_experience: experience.trim(),
        p_recent_jobs: recent.trim() || null, p_photo: paths[0], p_record: paths[1], p_residence: paths[2], p_cv: paths[3],
        p_address: address.trim(),
      });
    } else {
      const docs: (string | null)[] = [await up(taxFile!, "vergi-levhasi")];
      if (authFile) docs.push(await up(authFile, "yetki-imza"));
      if (otherFile) docs.push(await up(otherFile, "diger"));
      if (docs.some((x) => !x)) { setBusy(false); return setErr("Belgeler yüklenemedi. Başvuru şu an kapalı olabilir ya da dosya türü/boyutu uygun değil; kontrol edip tekrar dene."); }
      result = await rpc(sb, "submit_dealer_application", {
        p_company: company.trim(), p_tax_office: taxOffice.trim(), p_tax_no: taxNo, p_contact: name.trim(), p_phone: phone,
        p_email: email.trim() || null, p_city: Number(city), p_district: district ? Number(district) : null,
        p_address: address.trim(), p_experience: experience.trim(), p_docs: docs,
      });
    }
    setBusy(false);
    if (result.error) return setErr(result.error);
    setDone(true);
  }

  if (done) {
    return (
      <div className="card card-wide">
        <h1>Başvurun alındı</h1>
        <p className="alert alert-ok" role="status">
          Başvurun ve belgelerin incelenecek. Uygun bulunursa seninle telefonla iletişime geçilir; panele giriş için kullanıcı adı ve geçici şifren verilir.
        </p>
        <p className="sub"><Link href="/" className="lnk">Ana sayfaya dön</Link></p>
      </div>
    );
  }

  return (
    <div className="card card-wide">
      <h1>{isValet ? "Vale başvurusu" : "Bayi başvurusu"}</h1>
      <p className="sub" style={{ marginTop: 0 }}>
        {isValet
          ? "Ekspertiz için müşterinin aracını bayiye götüren ve geri getiren vale olmak istiyorsan formu doldur. Başvurun incelenir."
          : "Ekspertiz hizmetini kendi işletmende vermek istiyorsan formu doldur. Başvurunuz incelenir ve uygun bulunursa size panel hesabı açılır."}
        {" "}Üyelik gerekmez.
      </p>
      <form onSubmit={onSubmit} noValidate>
        <div className="grid2">
          {!isValet && (
            <>
              <div className="fld"><label htmlFor="company">Firma ünvanı</label><input id="company" autoComplete="organization" value={company} onChange={(e) => setCompany(e.target.value)} /></div>
              <div className="fld"><label htmlFor="taxOffice">Vergi dairesi</label><input id="taxOffice" value={taxOffice} onChange={(e) => setTaxOffice(e.target.value)} /></div>
              <div className="fld"><label htmlFor="taxNo">Vergi numarası</label><input id="taxNo" inputMode="numeric" maxLength={10} value={taxNo} onChange={(e) => setTaxNo(e.target.value.replace(/\D/g, ""))} /></div>
            </>
          )}
          <div className="fld"><label htmlFor="name">{isValet ? "Ad soyad" : "Yetkili kişi (ad soyad)"}</label><input id="name" autoComplete="name" value={name} onChange={(e) => setName(e.target.value)} /></div>
          <div className="fld"><label htmlFor="phone">Telefon</label><input id="phone" type="tel" inputMode="tel" autoComplete="tel" placeholder="05xx xxx xx xx" value={phone} onChange={(e) => setPhone(e.target.value)} /></div>
          <div className="fld"><label htmlFor="email">E-posta (isteğe bağlı)</label><input id="email" type="email" autoComplete="email" value={email} onChange={(e) => setEmail(e.target.value)} /></div>
          <div className="fld">
            <label htmlFor="city">İl</label>
            <select id="city" value={city} onChange={(e) => setCity(e.target.value)}>
              <option value="">Seç</option>
              {cities.map((c) => <option key={c.id} value={c.id}>{c.name}</option>)}
            </select>
          </div>
          <div className="fld">
            <label htmlFor="district">İlçe (isteğe bağlı)</label>
            <select id="district" value={district} onChange={(e) => setDistrict(e.target.value)} disabled={!city}>
              <option value="">Seç</option>
              {districts.map((d) => <option key={d.id} value={d.id}>{d.name}</option>)}
            </select>
          </div>
          {isValet && (
            <div className="fld">
              <label htmlFor="license">Ehliyet sınıfı</label>
              <select id="license" value={license} onChange={(e) => setLicense(e.target.value)}>
                {["B", "C", "D", "E", "Diğer"].map((l) => <option key={l} value={l}>{l}</option>)}
              </select>
            </div>
          )}
        </div>
        <div className="fld"><label htmlFor="address">Açık adres</label><textarea id="address" rows={2} maxLength={300} value={address} onChange={(e) => setAddress(e.target.value)} /></div>
        <div className="fld">
          <label htmlFor="exp">{isValet ? "Deneyimin" : "Sektör deneyiminiz"}</label>
          <textarea id="exp" rows={3} value={experience} onChange={(e) => setExperience(e.target.value)} />
          <small>{isValet ? "Kaç yıldır araç kullanıyorsun, daha önce benzer iş yaptın mı?" : "Kaç yıldır hizmet veriyorsunuz, hangi alanlarda?"}</small>
        </div>
        {isValet && (
          <div className="fld"><label htmlFor="recent">Son çalıştığın yerler (isteğe bağlı)</label><textarea id="recent" rows={2} value={recent} onChange={(e) => setRecent(e.target.value)} /></div>
        )}
        <h2 style={{ fontSize: 16, margin: "8px 0 12px" }}>Belgeler</h2>
        <div className="grid2">
          {isValet ? (
            <>
              <FileField id="photo" label="Fotoğraf" hint="Yüzünün net göründüğü bir fotoğraf (JPG ya da PNG, en çok 10 MB)." file={photo} onFile={setPhoto} />
              <FileField id="record" label="Sicil kaydı (adli sicil)" file={record} onFile={setRecord} />
              <FileField id="residence" label="İkametgah belgesi" file={residence} onFile={setResidence} />
              <FileField id="cv" label="CV" file={cv} onFile={setCv} />
            </>
          ) : (
            <>
              <FileField id="taxFile" label="Vergi levhası" file={taxFile} onFile={setTaxFile} />
              <FileField id="authFile" label="İmza sirküleri / yetki belgesi (isteğe bağlı)" file={authFile} onFile={setAuthFile} />
              <FileField id="otherFile" label="Diğer belge (isteğe bağlı)" file={otherFile} onFile={setOtherFile} />
            </>
          )}
        </div>
        <label style={{ display: "flex", gap: 8, alignItems: "flex-start", fontSize: 14, margin: "4px 0 16px" }}>
          <input type="checkbox" checked={kvkk} onChange={(e) => setKvkk(e.target.checked)} style={{ marginTop: 3 }} />
          <span>Başvuru için verdiğim bilgi ve belgelerin, başvurumun değerlendirilmesi amacıyla işlenmesini kabul ediyorum.</span>
        </label>
        {docs.map((x) => (
          <div key={x.code} style={{ margin: "0 0 12px" }}>
            <LegalCheckbox docs={[x]} checked={!!docOk[x.code]} onChange={(v) => setDocOk((o) => ({ ...o, [x.code]: v }))}>
              {(open) => <><DocLink code={x.code} open={open}>{x.title}</DocLink> metnini okudum, kabul ediyorum.</>}
            </LegalCheckbox>
          </div>
        ))}
        {err && <p className="alert alert-err" role="alert">{err}</p>}
        <button type="submit" className="btn btn-p" disabled={busy}>{busy ? "Gönderiliyor…" : "Başvuruyu gönder"}</button>
      </form>
    </div>
  );
}
