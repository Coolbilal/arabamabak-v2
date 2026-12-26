"use client";
import { useCallback, useEffect, useRef, useState, type CSSProperties } from "react";
import { usePathname } from "next/navigation";
import { createAnonClient } from "@/lib/supabase/anon";
import {
  OPEN_EVENT, isTrackingExcluded, newVisitorId, readConsent, writeConsent,
  type CookieCfg, type CookieItem, type Consent,
} from "@/lib/cookies";
import { LegalModal } from "@/components/LegalModal";

// ---- Google Analytics: yalnızca istatistik onayı varken yüklenir; onay geri çekilince durur ----
type Gtag = (...a: unknown[]) => void;
type W = Window & { dataLayer?: unknown[]; gtag?: Gtag } & Record<string, unknown>;
const win = () => window as unknown as W;

function loadGa(id: string) {
  const w = win();
  w[`ga-disable-${id}`] = false;
  if (!w.gtag) {
    w.dataLayer = w.dataLayer || [];
    const dl = w.dataLayer;
    // gtag, dataLayer'a `arguments` nesnesinin kendisini ister
    w.gtag = function () { dl.push(arguments); } as Gtag;
    w.gtag("consent", "default", { analytics_storage: "denied", ad_storage: "denied", ad_user_data: "denied", ad_personalization: "denied", wait_for_update: 500 });
    w.gtag("js", new Date());
    w.gtag("config", id, { send_page_view: false, allow_google_signals: false, allow_ad_personalization_signals: false });
    if (!document.getElementById("ab-ga")) {
      const s = document.createElement("script");
      s.id = "ab-ga";
      s.async = true;
      s.src = `https://www.googletagmanager.com/gtag/js?id=${encodeURIComponent(id)}`;
      document.head.appendChild(s);
    }
  }
  w.gtag("consent", "update", { analytics_storage: "granted" });
}

function pauseGa(id: string) {
  const w = win();
  w[`ga-disable-${id}`] = true;
}

function clearGaCookies() {
  const names = document.cookie.split(";").map((c) => c.trim().split("=")[0]).filter((n) => n === "_ga" || n === "_gid" || n === "_gat" || n.startsWith("_ga_") || n.startsWith("_gat_"));
  if (!names.length) return;
  const parts = location.hostname.split(".");
  const domains = ["", location.hostname, ...parts.slice(0, -1).map((_, i) => "." + parts.slice(i).join("."))];
  for (const n of names) for (const d of domains) document.cookie = `${n}=; Max-Age=0; Path=/${d ? `; Domain=${d}` : ""}`;
}

function stopGa(id: string) {
  const w = win();
  w[`ga-disable-${id}`] = true;
  if (w.gtag) w.gtag("consent", "update", { analytics_storage: "denied" });
  clearGaCookies();
}

// Onay kaydı (ispat): rastgele kimlik + seçim + sürüm. Kişi bilgisi gönderilmez; başarısız olursa sessizce geçilir.
function recordConsent(cfg: CookieCfg, c: Consent) {
  if (!cfg.store) return;
  try {
    void createAnonClient().rpc("record_cookie_consent", { p_visitor: c.id, p_version: c.version, p_statistics: c.stats }).then(() => undefined, () => undefined);
  } catch { /* kayıt en iyi çabayla yapılır */ }
}

function CookieTable({ items }: { items: CookieItem[] }) {
  if (!items.length) return null;
  return (
    <details className="ck-det">
      <summary>Bu gruptaki çerezler ({items.length})</summary>
      <div className="ck-tw">
        <table className="ck-tb">
          <thead><tr><th>Ad</th><th>Ne için</th><th>Süre</th><th>Sağlayıcı</th></tr></thead>
          <tbody>{items.map((c, i) => <tr key={c.name + i}><td><code>{c.name}</code></td><td>{c.purpose}</td><td>{c.duration}</td><td>{c.provider}</td></tr>)}</tbody>
        </table>
      </div>
    </details>
  );
}

export default function CookieConsent({ cfg }: { cfg: CookieCfg }) {
  const pathname = usePathname() ?? "/";
  const [mounted, setMounted] = useState(false);
  const [consent, setConsent] = useState<Consent | null>(null);
  const [showPrefs, setShowPrefs] = useState(false);
  const [draft, setDraft] = useState(false);
  const [policyOk, setPolicyOk] = useState(false);
  const [policyOpen, setPolicyOpen] = useState(false);
  const bar = useRef<HTMLDivElement | null>(null);

  const valid = consent !== null && consent.version === cfg.version;
  const showBar = mounted && cfg.active && !valid && !showPrefs;
  const stats = valid && consent!.stats;

  // İlk yükleme: seçim çerezini oku
  useEffect(() => { setConsent(readConsent()); setMounted(true); }, []);

  // Çerez politikası yayında mı? (yayında değilse bağlantı gösterilmez)
  useEffect(() => {
    if (!cfg.active) return;
    let live = true;
    createAnonClient().rpc("get_legal_document", { p_code: "cookie" }).then(
      (r) => { if (live) setPolicyOk(!r.error && !!r.data); },
      () => undefined,
    );
    return () => { live = false; };
  }, [cfg.active]);

  // Alt bilgideki "Çerez tercihleri" bağlantısı pencereyi açar
  useEffect(() => {
    if (!cfg.active) return;
    const open = () => { setDraft(valid ? consent!.stats : false); setShowPrefs(true); };
    window.addEventListener(OPEN_EVENT, open);
    return () => window.removeEventListener(OPEN_EVENT, open);
  }, [cfg.active, valid, consent]);

  // Şerit sayfanın altındaki yazıları kapatmasın
  useEffect(() => {
    if (!showBar || !bar.current) return;
    const h = bar.current.offsetHeight;
    const prev = document.body.style.paddingBottom;
    document.body.style.paddingBottom = `${h}px`;
    return () => { document.body.style.paddingBottom = prev; };
  }, [showBar]);

  // Pencere açıkken Esc ile kapat
  useEffect(() => {
    if (!showPrefs) return;
    const k = (e: KeyboardEvent) => { if (e.key === "Escape") setShowPrefs(false); };
    document.addEventListener("keydown", k);
    const prev = document.body.style.overflow;
    document.body.style.overflow = "hidden";
    return () => { document.removeEventListener("keydown", k); document.body.style.overflow = prev; };
  }, [showPrefs]);

  // Takip: yalnızca ayar açık + kimlik dolu + istatistik onayı varken; üye ve gizli bağlantı sayfalarında hiç çalışmaz
  useEffect(() => {
    if (!mounted || !cfg.active || !cfg.gaId) return;
    if (!stats) { if (win().gtag) stopGa(cfg.gaId); return; }
    if (isTrackingExcluded(pathname)) { if (win().gtag) pauseGa(cfg.gaId); return; }
    loadGa(cfg.gaId);
    const t = window.setTimeout(() => {
      const w = win();
      // adres sorgusuz gönderilir (kişisel bilgi ya da anahtar sızmasın)
      w.gtag?.("set", { page_location: location.origin + pathname, page_path: pathname });
      w.gtag?.("event", "page_view", { page_title: document.title });
    }, 400);
    return () => window.clearTimeout(t);
  }, [mounted, cfg.active, cfg.gaId, stats, pathname]);

  const save = useCallback((s: boolean) => {
    const c: Consent = { version: cfg.version, stats: s, id: consent?.id ?? newVisitorId() };
    writeConsent(c);
    setConsent(c);
    setShowPrefs(false);
    recordConsent(cfg, c);
  }, [cfg, consent]);

  if (!mounted || !cfg.active) return null;

  return (
    <>
      {showBar && (
        <div
          className="ck-bar" role="region" aria-label={cfg.title} ref={bar}
          style={{ "--ck-bg": cfg.colors.barBg, "--ck-text": cfg.colors.barText, "--ck-btn-bg": cfg.colors.btnBg, "--ck-btn-text": cfg.colors.btnText } as CSSProperties}
        >
          <p className="ck-txt">
            {cfg.text}
            {policyOk && <> <button type="button" className="lnk lg-link ck-pol" onClick={() => setPolicyOpen(true)}>{cfg.policy}</button></>}
          </p>
          <div className="ck-btns">
            <button type="button" className="btn-ck" onClick={() => save(false)}>{cfg.reject}</button>
            <button type="button" className="btn-ck" onClick={() => { setDraft(false); setShowPrefs(true); }}>{cfg.prefs}</button>
            <button type="button" className="btn-ck" onClick={() => save(true)}>{cfg.accept}</button>
          </div>
        </div>
      )}

      {showPrefs && (
        <div className="lg-back ck-back" onClick={() => setShowPrefs(false)}>
          <div className="lg-box" role="dialog" aria-modal="true" aria-label={cfg.title} onClick={(e) => e.stopPropagation()}>
            <div className="lg-head">
              <h2>{cfg.title}</h2>
              <button type="button" className="lg-x" onClick={() => setShowPrefs(false)} aria-label="Kapat">×</button>
            </div>
            <div className="lg-scroll">
              <div className="ck-cat">
                <div className="ck-cat-h"><strong>Zorunlu çerezler</strong><span className="ck-lock">Her zaman açık</span></div>
                <p>{cfg.necessaryDesc}</p>
                <CookieTable items={cfg.list.filter((c) => c.category === "necessary")} />
              </div>
              <div className="ck-cat">
                <div className="ck-cat-h">
                  <strong id="ck-stats-t">İstatistik çerezleri</strong>
                  <label className="ck-sw">
                    <input type="checkbox" checked={draft} onChange={(e) => setDraft(e.target.checked)} aria-labelledby="ck-stats-t" />
                    <span className="ck-tr" aria-hidden="true" />
                  </label>
                </div>
                <p>{cfg.statsDesc}</p>
                <CookieTable items={cfg.list.filter((c) => c.category === "statistics")} />
              </div>
              {policyOk && <p><button type="button" className="lnk lg-link" onClick={() => setPolicyOpen(true)}>{cfg.policy}</button></p>}
            </div>
            <div className="lg-foot">
              <button type="button" className="btn btn-ghost" onClick={() => setShowPrefs(false)}>Vazgeç</button>
              <button type="button" className="btn btn-p" onClick={() => save(draft)}>{cfg.save}</button>
            </div>
          </div>
        </div>
      )}

      {policyOpen && <LegalModal code="cookie" title={cfg.policy} onClose={() => setPolicyOpen(false)} />}
    </>
  );
}

// Alt bilgideki "Çerez tercihleri" bağlantısı (yalnızca şerit etkinse gösterilir)
export function CookiePrefsLink({ label = "Çerez tercihleri" }: { label?: string }) {
  return <button type="button" className="ck-link" onClick={() => window.dispatchEvent(new Event(OPEN_EVENT))}>{label}</button>;
}
