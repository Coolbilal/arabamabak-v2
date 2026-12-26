// Çerez ayarları (admin panelinde "Çerez ayarları"). Kaynak: core.settings `cookie.*` (herkese açık).
// Bu dosya hem sunucuda hem tarayıcıda kullanılır; React `cache` YOK (sunucu okuyucusu cookies-server.ts içinde).

export type CookieItem = { name: string; purpose: string; duration: string; category: "necessary" | "statistics"; provider: string };

export type CookieCfg = {
  // Şerit yalnızca ayar açıksa VE Analytics ölçüm kimliği girilmişse görünür.
  active: boolean;
  gaId: string;
  version: number;
  store: boolean;
  text: string; reject: string; prefs: string; accept: string; save: string; title: string; policy: string;
  necessaryDesc: string; statsDesc: string;
  list: CookieItem[];
  // Alt şeridin renkleri (admin: Çerez ayarları > Renkler). Tercih penceresi sitenin genel renginde kalır.
  colors: CookieColors;
};

export type CookieColors = { barBg: string; barText: string; btnBg: string; btnText: string };
export const COOKIE_COLORS_DEFAULT: CookieColors = { barBg: "#FFFFFF", barText: "#1F2328", btnBg: "#FFFFFF", btnText: "#14295A" };
const HEX = /^#[0-9A-Fa-f]{6}$/;
const hex = (v: unknown, d: string) => (typeof v === "string" && HEX.test(v) ? v.toUpperCase() : d);

export const COOKIE_DEFAULT: CookieCfg = {
  active: false, gaId: "", version: 1, store: true,
  text: "Sitemizi geliştirmek için istatistik çerezleri kullanıyoruz. Zorunlu çerezler her zaman açıktır.",
  reject: "Reddet", prefs: "Tercihler", accept: "Kabul et", save: "Kaydet", title: "Çerez tercihleri", policy: "Çerez politikası",
  necessaryDesc: "Giriş yapabilmeniz, oturumunuzun sürmesi ve çerez tercihinizin hatırlanması için gerekir. Kapatılamaz.",
  statsDesc: "Sitenin hangi bölümlerinin kullanıldığını anlamamıza yardım eder. Sizi kişi olarak tanımlamayan toplu istatistik üretir. İstediğiniz zaman kapatabilirsiniz.",
  list: [],
  colors: COOKIE_COLORS_DEFAULT,
};

const str = (v: unknown, d: string) => (typeof v === "string" && v.trim() !== "" ? v : d);

export function parseCookieCfg(s: Record<string, unknown> | null | undefined): CookieCfg {
  if (!s || typeof s !== "object") return COOKIE_DEFAULT;
  const D = COOKIE_DEFAULT;
  const gaId = typeof s["cookie.ga_id"] === "string" && /^G-[A-Z0-9]{4,20}$/.test(s["cookie.ga_id"] as string) ? (s["cookie.ga_id"] as string) : "";
  const ver = Number(s["cookie.version"]);
  const rawList = s["cookie.list"];
  const list: CookieItem[] = Array.isArray(rawList)
    ? (rawList as Record<string, unknown>[])
        .filter((x) => x && typeof x.name === "string" && typeof x.purpose === "string" && (x.category === "necessary" || x.category === "statistics"))
        .map((x) => ({ name: String(x.name), purpose: String(x.purpose), duration: String(x.duration ?? ""), category: x.category as CookieItem["category"], provider: String(x.provider ?? "") }))
    : [];
  return {
    active: s["cookie.banner_enabled"] !== false && gaId !== "",
    gaId,
    version: Number.isInteger(ver) && ver >= 1 ? ver : 1,
    store: s["cookie.store_consent"] !== false,
    text: str(s["cookie.banner_text"], D.text), reject: str(s["cookie.btn_reject"], D.reject), prefs: str(s["cookie.btn_prefs"], D.prefs),
    accept: str(s["cookie.btn_accept"], D.accept), save: str(s["cookie.btn_save"], D.save), title: str(s["cookie.modal_title"], D.title),
    policy: str(s["cookie.policy_label"], D.policy),
    necessaryDesc: str(s["cookie.necessary_desc"], D.necessaryDesc), statsDesc: str(s["cookie.stats_desc"], D.statsDesc),
    list,
    colors: {
      barBg: hex(s["cookie.bar_bg"], COOKIE_COLORS_DEFAULT.barBg), barText: hex(s["cookie.bar_text"], COOKIE_COLORS_DEFAULT.barText),
      btnBg: hex(s["cookie.btn_bg"], COOKIE_COLORS_DEFAULT.btnBg), btnText: hex(s["cookie.btn_text"], COOKIE_COLORS_DEFAULT.btnText),
    },
  };
}

// ---------- Tarayıcı tarafı: seçim çerezi ----------
// Biçim: <sürüm>.<0|1>.<rastgele kimlik>  örn. 2.1.0b9c...  (kişi bilgisi yok)
export const CONSENT_COOKIE = "ab_consent";
export const OPEN_EVENT = "ab-cookie-open";
export type Consent = { version: number; stats: boolean; id: string };

const RE = /^(\d{1,9})\.([01])\.([0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12})$/;

export function readConsent(): Consent | null {
  if (typeof document === "undefined") return null;
  const m = document.cookie.split(";").map((c) => c.trim()).find((c) => c.startsWith(CONSENT_COOKIE + "="));
  if (!m) return null;
  const p = RE.exec(decodeURIComponent(m.slice(CONSENT_COOKIE.length + 1)));
  return p ? { version: Number(p[1]), stats: p[2] === "1", id: p[3] } : null;
}

export function writeConsent(c: Consent): void {
  const secure = typeof location !== "undefined" && location.protocol === "https:" ? "; Secure" : "";
  document.cookie = `${CONSENT_COOKIE}=${c.version}.${c.stats ? 1 : 0}.${c.id}; Max-Age=${60 * 60 * 24 * 365}; Path=/; SameSite=Lax${secure}`;
}

export function newVisitorId(): string {
  if (typeof crypto !== "undefined" && typeof crypto.randomUUID === "function") return crypto.randomUUID();
  const h = (n: number) => Array.from({ length: n }, () => Math.floor(Math.random() * 16).toString(16)).join("");
  return `${h(8)}-${h(4)}-4${h(3)}-a${h(3)}-${h(12)}`;
}

// Takip kodunun HİÇ çalışmaması gereken sayfalar: üye alanları, giriş/şifre, gizli bağlantılar (güvence bağlantısındaki anahtar Google'a gitmesin).
const EXCLUDED = ["/hesabim", "/cuzdan", "/giris", "/uye-ol", "/sifremi-unuttum", "/sifre-yenile", "/auth", "/kurumsal-basvuru", "/ilan-ver", "/guvence", "/api"];
export function isTrackingExcluded(path: string): boolean {
  return EXCLUDED.some((p) => path === p || path.startsWith(p + "/")) || /\/acik-artirmaya-cik\/?$/.test(path);
}
