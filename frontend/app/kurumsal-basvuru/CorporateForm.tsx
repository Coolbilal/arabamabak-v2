"use client";
import Link from "next/link";
import { useEffect, useState, type FormEvent } from "react";
import { createBrowserSupabase } from "@/lib/supabase/client";
import { validTc } from "@/lib/auth/validate";
import { rpc, type Named } from "@/lib/listing/api";

const MAX_BYTES = 10 * 1024 * 1024;
const EXT: Record<string, string> = { "application/pdf": "pdf", "image/jpeg": "jpg", "image/png": "png" };

type Corporate = { status: string; company_name?: string; decision_note?: string | null };

function fileProblem(f: File | null, label: string): string | null {
  if (!f) return `${label} dosyasını seç.`;
  if (!EXT[f.type]) return `${label}: yalnızca PDF, JPG veya PNG yüklenebilir.`;
  if (f.size > MAX_BYTES) return `${label}: dosya 10 MB'dan büyük olamaz.`;
  return null;
}

export default function CorporateForm() {
  const [state, setState] = useState<"loading" | "form" | "pending" | "approved" | "suspended">("loading");
  const [prevNote, setPrevNote] = useState<string | null>(null);
  const [company, setCompany] = useState("");
  const [short, setShort] = useState("");
  const [taxOffice, setTaxOffice] = useState("");
  const [taxNo, setTaxNo] = useState("");
  const [repName, setRepName] = useState("");
  const [repTc, setRepTc] = useState("");
  const [cities, setCities] = useState<Named[]>([]);
  const [districts, setDistricts] = useState<Named[]>([]);
  const [city, setCity] = useState("");
  const [district, setDistrict] = useState("");
  const [address, setAddress] = useState("");
  const [taxFile, setTaxFile] = useState<File | null>(null);
  const [eidsFile, setEidsFile] = useState<File | null>(null);
  const [busy, setBusy] = useState(false);
  const [err, setErr] = useState<string | null>(null);
  const [done, setDone] = useState(false);

  useEffect(() => {
    (async () => {
      const sb = createBrowserSupabase();
      const { data: u } = await sb.auth.getUser();
      if (!u.user) return window.location.assign("/giris?next=/kurumsal-basvuru");
      const { data } = await sb.rpc("my_corporate");
      const c = (data ?? { status: "none" }) as Corporate;
      if (c.status === "pending" || c.status === "approved" || c.status === "suspended") return setState(c.status);
      if (c.status === "rejected") setPrevNote(c.decision_note ?? null);
      setState("form");
    })();
  }, []);

  useEffect(() => { rpc<Named[]>(createBrowserSupabase(), "list_cities").then((r) => setCities(r.data ?? [])); }, []);
  useEffect(() => {
    setDistricts([]);
    if (city) rpc<Named[]>(createBrowserSupabase(), "list_districts", { p_city: Number(city) }).then((r) => setDistricts(r.data ?? []));
  }, [city]);

  async function onSubmit(e: FormEvent) {
    e.preventDefault();
    setErr(null);
    if (company.trim().length < 3) return setErr("Firma ünvanını yaz.");
    if (short.trim().length < 2 || short.trim().length > 30) return setErr("Kısa ad 2-30 karakter olmalı. Teklif listesinde bu ad görünür.");
    if (taxOffice.trim().length < 2) return setErr("Vergi dairesini yaz.");
    if (!/^[0-9]{10}$/.test(taxNo)) return setErr("Vergi numarası 10 haneli olmalı.");
    if (!city || !district) return setErr("Firmanın ilini ve ilçesini seç.");
    if (address.trim().length < 10) return setErr("Firmanın açık adresini yaz (mahalle, sokak, bina no; en az 10 karakter).");
    if (repName.trim().length < 3) return setErr("Yetkili ad soyadını yaz.");
    if (!validTc(repTc)) return setErr("Yetkilinin T.C. kimlik numarası geçersiz.");
    const p1 = fileProblem(taxFile, "Vergi levhası");
    if (p1) return setErr(p1);
    const p2 = fileProblem(eidsFile, "EİDS yetki belgesi");
    if (p2) return setErr(p2);

    setBusy(true);
    const sb = createBrowserSupabase();
    const { data: u } = await sb.auth.getUser();
    if (!u.user) return window.location.assign("/giris?next=/kurumsal-basvuru");
    const stamp = Date.now();
    const taxPath = `${u.user.id}/${stamp}-vergi-levhasi.${EXT[taxFile!.type]}`;
    const eidsPath = `${u.user.id}/${stamp}-eids-yetki.${EXT[eidsFile!.type]}`;
    const up1 = await sb.storage.from("corporate-docs").upload(taxPath, taxFile!, { contentType: taxFile!.type, upsert: false });
    const up2 = up1.error ? up1 : await sb.storage.from("corporate-docs").upload(eidsPath, eidsFile!, { contentType: eidsFile!.type, upsert: false });
    if (up1.error || up2.error) {
      setBusy(false);
      return setErr("Belgeler yüklenemedi. Dosya türünü ve boyutunu kontrol edip tekrar dene.");
    }
    // T.C. kimlik numarası yalnızca bu istekte sunucuya gider; sunucuda şifreli saklanır.
    const { error } = await sb.rpc("apply_corporate", {
      p_company: company.trim(), p_short: short.trim(), p_tax_office: taxOffice.trim(), p_tax_no: taxNo,
      p_rep_name: repName.trim(), p_rep_tc: repTc, p_tax_cert_path: taxPath, p_eids_path: eidsPath,
      p_city: Number(city), p_district: Number(district), p_address: address.trim(),
    });
    setBusy(false);
    if (error) return setErr(error.message);
    setRepTc("");
    setDone(true);
  }

  if (state === "loading") return <div className="card card-wide"><p className="sub">Yükleniyor…</p></div>;
  if (done || state === "pending") {
    return (
      <div className="card card-wide">
        <h1>Başvurun alındı</h1>
        <p className="alert alert-info" role="status">Belgelerin inceleniyor. Onaylandığında kurumsal üyeliğin aktif olur ve paket sayfasını görürsün.</p>
        <p className="sub"><Link href="/hesabim" className="lnk">Hesabıma dön</Link></p>
      </div>
    );
  }
  if (state === "approved" || state === "suspended") {
    return (
      <div className="card card-wide">
        <h1>Kurumsal üyelik</h1>
        <p className={state === "approved" ? "alert alert-ok" : "alert alert-err"}>
          {state === "approved" ? "Kurumsal üyeliğin aktif." : "Kurumsal üyeliğin askıya alındı."}
        </p>
        <p className="sub"><Link href="/hesabim" className="lnk">Hesabıma dön</Link></p>
      </div>
    );
  }

  return (
    <div className="card card-wide">
      <h1>Kurumsal üyelik başvurusu</h1>
      {prevNote && <p className="alert alert-err">Önceki başvurun reddedildi. Neden: {prevNote}</p>}
      <p className="sub" style={{ marginTop: 0 }}>Başvurun admin tarafından incelenir. Onaylanınca kurumsal üyeliğin aktif olur.</p>
      <form onSubmit={onSubmit} noValidate>
        <div className="grid2">
          <div className="fld">
            <label htmlFor="company">Firma ünvanı</label>
            <input id="company" autoComplete="organization" value={company} onChange={(e) => setCompany(e.target.value)} />
          </div>
          <div className="fld">
            <label htmlFor="short">Kısa ad</label>
            <input id="short" maxLength={30} value={short} onChange={(e) => setShort(e.target.value)} />
            <small>Teklif listesinde bu ad görünür (en çok 30 karakter).</small>
          </div>
          <div className="fld">
            <label htmlFor="taxOffice">Vergi dairesi</label>
            <input id="taxOffice" value={taxOffice} onChange={(e) => setTaxOffice(e.target.value)} />
          </div>
          <div className="fld">
            <label htmlFor="taxNo">Vergi numarası</label>
            <input id="taxNo" inputMode="numeric" maxLength={10} value={taxNo} onChange={(e) => setTaxNo(e.target.value.replace(/\D/g, ""))} />
          </div>
          <div className="fld">
            <label htmlFor="firmCity">Firma ili</label>
            <select id="firmCity" value={city} onChange={(e) => { setCity(e.target.value); setDistrict(""); }}>
              <option value="">Seç</option>{cities.map((c) => <option key={c.id} value={c.id}>{c.name}</option>)}
            </select>
          </div>
          <div className="fld">
            <label htmlFor="firmDistrict">Firma ilçesi</label>
            <select id="firmDistrict" value={district} onChange={(e) => setDistrict(e.target.value)} disabled={!city}>
              <option value="">Seç</option>{districts.map((x) => <option key={x.id} value={x.id}>{x.name}</option>)}
            </select>
          </div>
          <div className="fld">
            <label htmlFor="repName">Yetkili ad soyad</label>
            <input id="repName" autoComplete="off" value={repName} onChange={(e) => setRepName(e.target.value)} />
          </div>
          <div className="fld">
            <label htmlFor="repTc">Yetkili T.C. kimlik no</label>
            <input id="repTc" inputMode="numeric" maxLength={11} autoComplete="off" value={repTc} onChange={(e) => setRepTc(e.target.value.replace(/\D/g, ""))} />
            <small>Şifreli saklanır, yalnızca yetkili admin görebilir.</small>
          </div>
          <div className="fld">
            <label htmlFor="taxFile">Vergi levhası</label>
            <input id="taxFile" type="file" accept="application/pdf,image/jpeg,image/png" onChange={(e) => setTaxFile(e.target.files?.[0] ?? null)} />
            <small>PDF, JPG veya PNG, en çok 10 MB.</small>
          </div>
          <div className="fld">
            <label htmlFor="eidsFile">EİDS yetki belgesi</label>
            <input id="eidsFile" type="file" accept="application/pdf,image/jpeg,image/png" onChange={(e) => setEidsFile(e.target.files?.[0] ?? null)} />
            <small>PDF, JPG veya PNG, en çok 10 MB.</small>
          </div>
        </div>
        <div className="fld">
          <label htmlFor="firmAddress">Firma açık adresi</label>
          <textarea id="firmAddress" rows={3} maxLength={300} value={address} onChange={(e) => setAddress(e.target.value)} placeholder="Mahalle, cadde/sokak, bina no" />
          <small>Başvuru incelemesi için gereklidir; ilanlarda yayınlanmaz.</small>
        </div>
        {err && <p className="alert alert-err" role="alert">{err}</p>}
        <button type="submit" className="btn btn-p" disabled={busy}>{busy ? "Gönderiliyor…" : "Başvuruyu gönder"}</button>
      </form>
    </div>
  );
}
