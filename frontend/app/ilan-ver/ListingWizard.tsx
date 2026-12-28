"use client";
import Link from "next/link";
import { useCallback, useEffect, useState } from "react";
import { createBrowserSupabase } from "@/lib/supabase/client";
import { draftFromListing, rpc, type Draft, type Kind, type Named, type PublicSettings, type VehicleTypeOpt } from "@/lib/listing/api";
import type { Ctx } from "./types";
import { StepCondition, StepInfo, StepLocation, StepPlate } from "./Steps";
import { StepFeatures } from "./StepFeatures";
import { StepPhotos } from "./StepPhotos";
import { StepPrice } from "./StepPriceReview";
import { StepReview } from "./StepReview";
import { LegalChecks, useLegal } from "@/components/LegalConsent";
import { DocLink, LegalCheckbox } from "@/components/LegalModal";

const TITLES = ["Başla", "Plaka", "Araç bilgileri", "Konum", "Durum", "Donanım", "Fotoğraflar", "Fiyat", "Önizleme"];

type Quota = { year_limit: number; year_used: number; year_remaining: number; max_live: number; live_now: number; can_submit_free: boolean };

export default function ListingWizard() {
  const [sb] = useState(() => createBrowserSupabase());
  const [ready, setReady] = useState(false);
  const [fatal, setFatal] = useState<string | null>(null);
  const [settings, setSettings] = useState<PublicSettings>({});
  const [d, setD] = useState<Draft | null>(null);
  const [step, setStep] = useState(0);

  const load = useCallback(async (id: string): Promise<Draft | null> => {
    const { data: l } = await rpc<any>(sb, "get_listing", { p_id: id });
    if (!l || !l.is_owner) { setFatal("İlan bulunamadı."); return null; }
    if (l.status !== "draft") { setFatal("Bu ilan gönderilmiş, artık bu formdan düzenlenemez."); return null; }
    const { data: cities } = await rpc<Named[]>(sb, "list_cities");
    const city = (cities ?? []).find((c) => c.name === l.city) ?? null;
    let districtId: number | null = null;
    if (city && l.district) {
      const { data: ds } = await rpc<Named[]>(sb, "list_districts", { p_city: city.id });
      districtId = (ds ?? []).find((x) => x.name === l.district)?.id ?? null;
    }
    const dr = draftFromListing(l, city?.id ?? null, districtId);
    const { data: ph } = await rpc<{ id: string; file_path: string }[]>(sb, "list_listing_photos", { p_id: id });
    dr.photos = (ph ?? []).map((p) => ({ id: p.id, path: p.file_path }));
    return dr;
  }, [sb]);

  useEffect(() => {
    (async () => {
      const { data: u } = await sb.auth.getUser();
      if (!u.user) return window.location.assign("/giris?next=/ilan-ver");
      const { data: s } = await rpc<PublicSettings>(sb, "get_public_settings");
      setSettings(s ?? {});
      const id = new URLSearchParams(window.location.search).get("id");
      if (id) {
        const dr = await load(id);
        if (dr) { setD(dr); setStep(dr.plateVerified ? 2 : 1); }
      }
      setReady(true);
    })();
  }, [sb, load]);

  const patch = useCallback((p: Partial<Draft>) => setD((o) => (o ? { ...o, ...p } : o)), []);
  const reload = useCallback(async () => { if (d) { const dr = await load(d.id); if (dr) setD(dr); } }, [d, load]);

  if (fatal) return <div className="card"><div className="alert alert-err">{fatal}</div><Link href="/ilan-ver" className="btn btn-n">Yeni ilan başlat</Link></div>;
  if (!ready) return <p>Yükleniyor…</p>;

  const ctx: Ctx | null = d ? {
    sb, d, settings, patch, reload,
    next: () => { setStep((s) => Math.min(s + 1, TITLES.length - 1)); window.scrollTo({ top: 0 }); },
    back: () => { setStep((s) => Math.max(s - 1, 1)); window.scrollTo({ top: 0 }); },
    goto: (n: number) => { setStep(Math.min(Math.max(n, 1), TITLES.length - 1)); window.scrollTo({ top: 0 }); },
  } : null;

  return (
    <div>
      <h1>İlan ver</h1>
      <ol className="wiz-steps" aria-label="Adımlar">
        {TITLES.map((t, i) => <li key={t} className={i === step ? "cur" : i < step ? "done" : ""}>{i + 1}. {t}</li>)}
      </ol>
      <div className="card card-wide">
        {step === 0 || !ctx ? (
          <StepStart sb={sb} settings={settings} onCreated={(dr) => {
            setD(dr); setStep(1);
            window.history.replaceState(null, "", `/ilan-ver?id=${dr.id}`);
          }} />
        ) : step === 1 ? <StepPlate {...ctx} />
        : step === 2 ? <StepInfo {...ctx} />
        : step === 3 ? <StepLocation {...ctx} />
        : step === 4 ? <StepCondition {...ctx} />
        : step === 5 ? <StepFeatures {...ctx} />
        : step === 6 ? <StepPhotos {...ctx} />
        : step === 7 ? <StepPrice {...ctx} />
        : <StepReview {...ctx} />}
      </div>
    </div>
  );
}

function StepStart({ sb, settings, onCreated }: { sb: ReturnType<typeof createBrowserSupabase>; settings: PublicSettings; onCreated: (d: Draft) => void }) {
  const [kind, setKind] = useState<Kind>("auction");
  const [types, setTypes] = useState<VehicleTypeOpt[]>([]);
  const [vt, setVt] = useState("");
  const [quota, setQuota] = useState<Quota | null>(null);
  const [busy, setBusy] = useState(false);
  const [err, setErr] = useState<string | null>(null);
  const legal = useLegal(sb, "listing");
  const [contactOk, setContactOk] = useState(false);
  const [contactDoc, setContactDoc] = useState(false);
  useEffect(() => {
    rpc<unknown>(sb, "get_legal_document", { p_code: "listing_contact" }).then(({ data }) => setContactDoc(!!data));
  }, [sb]);
  const contactText = String(settings["text.listing_contact_consent"] ?? "İletişim bilgilerimin ilan altında yayınlanmasını kabul ediyorum.");

  useEffect(() => {
    (async () => {
      const { data } = await rpc<VehicleTypeOpt[]>(sb, "list_vehicle_types");
      setTypes(data ?? []);
      const { data: q } = await rpc<Quota[]>(sb, "my_listing_quota");
      setQuota(Array.isArray(q) ? q[0] ?? null : (q as unknown as Quota | null));
    })();
  }, [sb]);

  const allowed = (t: VehicleTypeOpt) => (kind === "auction" ? t.allow_auction : t.allow_free);
  useEffect(() => { if (vt && !types.find((t) => t.code === vt && allowed(t))) setVt(""); }, [kind, types]); // eslint-disable-line react-hooks/exhaustive-deps
  const fee = Number(settings["auction.listing_fee"] ?? 0);

  async function start() {
    setErr(null);
    if (!vt) return setErr("Araç sınıfını seç.");
    if (!legal.ok) return setErr("Devam etmek için metinleri kabul etmelisin.");
    if (!contactOk) return setErr("Devam etmek için iletişim bilgilerinin ilanda yayınlanmasını kabul etmelisin.");
    setBusy(true);
    const lerr = await legal.accept();
    if (lerr) { setBusy(false); return setErr(lerr); }
    const { data, error } = await rpc<string>(sb, "create_listing_draft", { p_kind: kind, p_vehicle_type: vt });
    if (error || !data) { setBusy(false); return setErr(error ?? "İlan başlatılamadı."); }
    await rpc(sb, "accept_listing_contact", { p_id: data });   // başarısız olursa önizleme adımında yeniden istenir
    onCreated({
      id: data, kind, vehicleType: vt, title: "", description: "", price: "", cityId: null, districtId: null, address: "", lat: null, lng: null,
      brandId: null, modelId: null, brand: null, model: null, modelYear: null, plateVerified: false,
      subModelName: "", engine: "", fuel: "", gear: "", body: "", drive: "", color: "", km: "",
      tramerStatus: "", tramerAmount: "", warranty: false, swapOk: false, firstOwner: false, paintSaved: false, featureIds: [], photos: [],
    });
  }

  return (
    <div>
      <h2>İlan türünü seç</h2>
      {err && <div className="alert alert-err" role="alert">{err}</div>}
      <fieldset className="kind">
        <legend className="sr-only">İlan türü</legend>
        <label className={"opt" + (kind === "auction" ? " on" : "")}>
          <input type="radio" name="kind" checked={kind === "auction"} onChange={() => setKind("auction")} />
          <span><strong>Açık artırma ilanı</strong><small>Aracın belirli bir saatte açık artırmaya çıkar, en yüksek teklif kazanır.{fee > 0 ? ` İlan ücreti ${fee} ₺.` : ""}</small></span>
        </label>
        <label className={"opt" + (kind === "free" ? " on" : "")}>
          <input type="radio" name="kind" checked={kind === "free"} onChange={() => setKind("free")} />
          <span><strong>Ücretsiz ilan</strong>
            <small>Sabit fiyatlı ilan.{quota ? ` Son 12 ayda ${quota.year_remaining}/${quota.year_limit} hakkın kaldı.` : ""}</small></span>
        </label>
      </fieldset>
      {kind === "free" && quota && !quota.can_submit_free && (
        <div className="alert alert-info">Şu an ücretsiz ilan hakkın görünmüyor (yayında {quota.live_now} ilanın var ya da yıllık hakkın doldu). Taslağı hazırlayabilirsin ama göndermek için hak gerekir; açık artırma ilanı vermeyi de deneyebilirsin.</div>
      )}
      <div className="fld">
        <label htmlFor="vt">Araç sınıfı</label>
        <select id="vt" value={vt} onChange={(e) => setVt(e.target.value)}>
          <option value="">Seç</option>
          {types.map((t) => <option key={t.code} value={t.code} disabled={!allowed(t)}>{t.label}{allowed(t) ? "" : " (şu an kapalı)"}</option>)}
        </select>
      </div>
      <div className="stack" style={{ gap: 6, margin: "12px 0" }}>
        <LegalChecks h={legal} />
        <LegalCheckbox docs={contactDoc ? [{ code: "listing_contact", title: "İletişim bilgisi yayın izni" }] : []} checked={contactOk} onChange={setContactOk}>
          {(open) => <>{contactText}{contactDoc && <> (<DocLink code="listing_contact" open={open}>ayrıntı</DocLink>)</>}</>}
        </LegalCheckbox>
      </div>
      <div className="wiz-nav">
        <Link href="/" className="btn btn-ghost">Vazgeç</Link>
        <button className="btn btn-p" type="button" onClick={start} disabled={busy || !legal.ok || !contactOk}>{busy ? "Hazırlanıyor…" : "Devam"}</button>
      </div>
    </div>
  );
}
