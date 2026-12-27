"use client";
import { useCallback, useEffect, useMemo, useState, type ReactNode } from "react";
import { useAdmin } from "@/components/AdminShell";
import { rpc } from "@/lib/admin/api";
import { Badge, Loading, Msg, PageHead } from "@/components/ui";

// Yayına alma ve alan adı rehberi. Veritabanını DEĞİŞTİRMEZ: yalnızca okur ve adımları sırayla gösterir.
// Alan adı ve "yaptım" işaretleri bu tarayıcıda saklanır (localStorage); gizli bilgi içermez.

type Overview = { settings?: Record<string, unknown> };
const LS_DOMAIN = "ab.guide.domain";
const LS_DONE = "ab.guide.done";

const okDomain = (d: string) => /^(?=.{4,100}$)([a-z0-9]([a-z0-9-]*[a-z0-9])?\.)+[a-z]{2,}$/.test(d);
const lsGet = (k: string) => { try { return localStorage.getItem(k) ?? ""; } catch { return ""; } };
const lsSet = (k: string, v: string) => { try { localStorage.setItem(k, v); } catch { /* sorun değil */ } };

function Copy({ text, label = "Kopyala" }: { text: string; label?: string }) {
  const [ok, setOk] = useState(false);
  return (
    <button type="button" className="btn btn-o" onClick={async () => {
      try { await navigator.clipboard.writeText(text); setOk(true); setTimeout(() => setOk(false), 1500); } catch { /* panoya yazılamadı */ }
    }}>{ok ? "Kopyalandı" : label}</button>
  );
}

type Probe = { state: "idle" | "busy" | "up" | "down"; at?: string };

export default function YayinaAlma() {
  const { sb } = useAdmin();
  const [domain, setDomain] = useState("");
  const [done, setDone] = useState<Record<string, boolean>>({});
  const [ov, setOv] = useState<Overview | null>(null);
  const [ovErr, setOvErr] = useState<string | null>(null);
  const [probe, setProbe] = useState<Record<string, Probe>>({});

  useEffect(() => {
    setDomain(lsGet(LS_DOMAIN) || "arabamabak.com");
    try { setDone(JSON.parse(lsGet(LS_DONE) || "{}") as Record<string, boolean>); } catch { setDone({}); }
  }, []);

  const load = useCallback(async () => {
    const r = await rpc<Overview>(sb, "admin_provider_overview");
    if (r.error) { setOvErr(r.error); setOv({}); return; }
    setOv(r.data ?? {});
  }, [sb]);
  useEffect(() => { void load(); }, [load]);

  const d = domain.trim().toLowerCase();
  const valid = okDomain(d);
  const hosts = useMemo(() => ({
    site: valid ? `www.${d}` : "", apex: valid ? d : "", admin: valid ? `yonetim.${d}` : "", panel: valid ? `panel.${d}` : "",
  }), [d, valid]);

  function toggle(k: string) {
    setDone((p) => { const n = { ...p, [k]: !p[k] }; lsSet(LS_DONE, JSON.stringify(n)); return n; });
  }
  function saveDomain(v: string) { setDomain(v); lsSet(LS_DOMAIN, v.trim().toLowerCase()); }

  // Tarayıcıdan "ulaşılıyor mu" denemesi. İçerik okunmaz (başka alan adı), yalnızca bağlantı kurulup kurulmadığına bakılır.
  async function check(host: string) {
    setProbe((p) => ({ ...p, [host]: { state: "busy" } }));
    try {
      const c = new AbortController();
      const t = setTimeout(() => c.abort(), 8000);
      await fetch(`https://${host}/`, { mode: "no-cors", cache: "no-store", signal: c.signal });
      clearTimeout(t);
      setProbe((p) => ({ ...p, [host]: { state: "up", at: new Date().toLocaleTimeString("tr-TR") } }));
    } catch {
      setProbe((p) => ({ ...p, [host]: { state: "down", at: new Date().toLocaleTimeString("tr-TR") } }));
    }
  }

  const s = ov?.settings ?? {};
  const msgUrl = String(s["outbox.site_url"] ?? "");
  const wantMsgUrl = valid ? `https://${hosts.site}` : "";
  const msgOk = msgUrl !== "" && (msgUrl === wantMsgUrl || msgUrl === `https://${hosts.apex}`);

  const authSite = valid ? `https://${hosts.site}` : "";
  const authRedirects = valid ? [
    `https://${hosts.site}/auth/callback`,
    `https://${hosts.apex}/auth/callback`,
    `https://arabamabak-web.vercel.app/auth/callback`,
  ] : [];

  const Step = ({ id, n, title, children }: { id: string; n: number; title: string; children: ReactNode }) => (
    <section className="card" style={{ marginBottom: 12 }}>
      <div className="row" style={{ justifyContent: "space-between", alignItems: "center" }}>
        <h3 style={{ margin: 0 }}>{n}. {title}</h3>
        <label className="row" style={{ gap: 6, cursor: "pointer" }}>
          <input type="checkbox" checked={!!done[id]} onChange={() => toggle(id)} />
          <span>{done[id] ? <Badge tone="green">Yaptım</Badge> : <span className="mute">Yaptım olarak işaretle</span>}</span>
        </label>
      </div>
      <div style={{ marginTop: 8 }}>{children}</div>
    </section>
  );

  const rows: { host: string; project: string; kind: string }[] = valid ? [
    { host: hosts.apex, project: "arabamabak-web (ana site)", kind: "A" },
    { host: hosts.site, project: "arabamabak-web (ana site)", kind: "CNAME" },
    { host: hosts.admin, project: "arabamabak-yonetim (yönetim paneli)", kind: "CNAME" },
    { host: hosts.panel, project: "arabamabak-panel (vale ve bayi paneli)", kind: "CNAME" },
  ] : [];

  const total = 6;
  const doneCount = ["vercel", "dns", "prot", "supa", "msg", "mail"].filter((k) => done[k]).length;

  return (
    <>
      <PageHead title="Yayına alma ve alan adı rehberi" sub="Siteyi kendi alan adına bağlamak için sırayla yapılacaklar. Bu sayfa hiçbir ayarı değiştirmez; yalnızca yol gösterir ve mevcut durumu kontrol eder." />
      <section className="card" style={{ marginBottom: 12 }}>
        <div className="fld">
          <label htmlFor="dom">Alan adın (örn. arabamabak.com)</label>
          <div className="row">
            <input id="dom" style={{ flex: 1, maxWidth: 360 }} value={domain} onChange={(e) => saveDomain(e.target.value)} placeholder="arabamabak.com" aria-invalid={domain !== "" && !valid} />
            <Badge tone={doneCount === total ? "green" : "yellow"}>{doneCount} / {total} adım işaretli</Badge>
          </div>
          {domain !== "" && !valid && <small style={{ color: "#b3261e" }}>Alan adı biçimi geçersiz (www. ya da https:// yazma).</small>}
          <small className="mute">Adresler buna göre hazırlanır: ana site {valid ? `${hosts.apex} ve ${hosts.site}` : "…"}, yönetim {valid ? hosts.admin : "…"}, vale/bayi paneli {valid ? hosts.panel : "…"}. İşaretlerin bu tarayıcıda saklanır.</small>
        </div>
      </section>

      {valid && (<>
        <Step id="vercel" n={1} title="Vercel: alan adlarını projelere ekle">
          <p className="sub">Vercel panelinde ilgili projeye girip <b>Settings → Domains</b> bölümünden ekle. İstersen bunu bana yaptırabilirsin; hangi kayıtları gireceğini de o zaman Vercel'in gösterdiği değerlerle birlikte yazarım.</p>
          <table className="ltable"><thead><tr><th>Alan adı</th><th>Hangi proje</th><th></th></tr></thead><tbody>
            {rows.map((r) => <tr key={r.host}><td><code>{r.host}</code></td><td>{r.project}</td><td><Copy text={r.host} /></td></tr>)}
          </tbody></table>
          <p className="mute" style={{ marginTop: 6 }}>Ana alan adını (www'suz) eklerken Vercel www'ya yönlendirmeyi önerir; ikisini de aynı projeye ekle ve birini yönlendirme yap.</p>
        </Step>

        <Step id="dns" n={2} title="Natro: DNS kayıtlarını gir">
          <p className="sub">Natro müşteri panelinde alan adının <b>DNS / Alan adı yönetimi</b> bölümüne gir ve kayıtları ekle. Aşağıdakiler Vercel'in genel değerleridir; Vercel bir alan adı eklerken farklı bir değer gösterirse <b>Vercel'in gösterdiğini</b> kullan.</p>
          <table className="ltable"><thead><tr><th>Tür</th><th>Ad (host)</th><th>Değer</th><th></th></tr></thead><tbody>
            <tr><td>A</td><td><code>@</code></td><td><code>76.76.21.21</code></td><td><Copy text="76.76.21.21" /></td></tr>
            <tr><td>CNAME</td><td><code>www</code></td><td><code>cname.vercel-dns.com</code></td><td><Copy text="cname.vercel-dns.com" /></td></tr>
            <tr><td>CNAME</td><td><code>yonetim</code></td><td><code>cname.vercel-dns.com</code></td><td><Copy text="cname.vercel-dns.com" /></td></tr>
            <tr><td>CNAME</td><td><code>panel</code></td><td><code>cname.vercel-dns.com</code></td><td><Copy text="cname.vercel-dns.com" /></td></tr>
          </tbody></table>
          <p className="mute" style={{ marginTop: 6 }}>Aynı ad için eski bir A/CNAME kaydı varsa önce onu sil. Kayıtların yayılması birkaç dakika ile birkaç saat sürebilir. Alan adının e-postası varsa (MX kayıtları) onlara dokunma.</p>
        </Step>

        <Step id="prot" n={3} title="Vercel: giriş korumasını kontrol et">
          <p className="sub">Projelerin şu an Vercel girişiyle korunduğunu biliyoruz. Ana sitenin alan adı herkese açık olmalı; ziyaretçi Vercel giriş ekranı görmemeli. Alan adını bağladıktan sonra aşağıdaki "Kontrol et" ve kendi telefonundan (başka bir ağdan, giriş yapmadan) siteyi aç.</p>
          <p className="sub">Vercel: proje → <b>Settings → Deployment Protection</b>. Ana sitede (arabamabak-web) üretim alan adının herkese açık olduğundan emin ol. Yönetim paneli için de aynısı gerekli: e-posta/SMS gönderen zamanlayıcı bu adresi çağıracak.</p>
          <table className="ltable"><thead><tr><th>Adres</th><th>Durum</th><th></th></tr></thead><tbody>
            {[hosts.site, hosts.apex, hosts.admin, hosts.panel].map((h) => {
              const p = probe[h]?.state ?? "idle";
              return (
                <tr key={h}><td><code>{h}</code></td>
                  <td>{p === "busy" ? <span className="mute">Deneniyor…</span> : p === "up" ? <Badge tone="green">Ulaşılıyor ({probe[h]?.at})</Badge> : p === "down" ? <Badge tone="red">Ulaşılamadı ({probe[h]?.at})</Badge> : <span className="mute">Henüz denenmedi</span>}</td>
                  <td><button type="button" className="btn btn-o" disabled={p === "busy"} onClick={() => check(h)}>Kontrol et</button> <a className="btn btn-o" href={`https://${h}`} target="_blank" rel="noopener noreferrer">Aç</a></td></tr>
              );
            })}
          </tbody></table>
          <p className="mute" style={{ marginTop: 6 }}>"Ulaşılıyor" yalnızca adresin yanıt verdiğini söyler (güvenlik sertifikası dahil). Sayfanın herkese açık olup olmadığını bu deneme gösteremez; onu giriş yapmadan başka bir cihazdan aç ve gör.</p>
        </Step>

        <Step id="supa" n={4} title="Supabase: giriş ve şifre sıfırlama adreslerini değiştir">
          <p className="sub">Bunu yapmazsan üyelere giden doğrulama ve şifre sıfırlama bağlantıları eski adrese gider. Supabase paneli → proje <b>arabamabak-v2</b> → <b>Authentication → URL Configuration</b>.</p>
          <div className="fld"><label>Site URL</label>
            <div className="row"><code style={{ flex: 1 }}>{authSite}</code><Copy text={authSite} /></div></div>
          <div className="fld"><label>Redirect URLs (hepsini ekle)</label>
            {authRedirects.map((u) => <div key={u} className="row" style={{ marginBottom: 4 }}><code style={{ flex: 1 }}>{u}</code><Copy text={u} /></div>)}
          </div>
          <p className="mute">Yönetim ve vale/bayi panelleri kullanıcı adı + şifre ile girer, onlar için ayrı adres eklemek gerekmez. Aynı sayfada "Sızdırılmış parola koruması"nı aç ve e-posta doğrulamasının açık olduğunu kontrol et.</p>
        </Step>

        <Step id="msg" n={5} title="Mesajlardaki site adresi (e-posta ve SMS bağlantıları)">
          {ov === null ? <Loading /> : ovErr ? <Msg kind="err">{ovErr}</Msg> : (
            <>
              <p className="sub">Bildirim e-postalarındaki "Ayrıntıyı aç" bağlantıları bu adresle başlar. Şu an kayıtlı değer: <code>{msgUrl || "(boş)"}</code> {msgOk ? <Badge tone="green">Doğru</Badge> : <Badge tone="yellow">Düzeltilecek</Badge>}</p>
              {!msgOk && <p className="sub">Olması gereken: <code>{wantMsgUrl}</code> <Copy text={wantMsgUrl} /> — <a href="/bildirim-kuyrugu">Bildirim kuyruğu → Sağlayıcılar</a> sekmesindeki "Site adresi" kutusuna yaz.</p>}
              <p className="mute">E-posta/SMS sağlayıcıları site bittikten sonra bağlanacağı için bu adım şimdilik beklemede kalabilir; kuyruk kapalıyken hiçbir mesaj gitmez.</p>
            </>
          )}
        </Step>

        <Step id="mail" n={6} title="E-posta gönderen alan adı (Resend DNS kayıtları)">
          <p className="sub">Resend hesabı açılınca Resend, alan adın için birkaç DNS kaydı (SPF, DKIM) verir. Bunları da Natro'da 2. adımdaki gibi eklersin. Kayıtlar Resend'e özel olduğundan buraya şimdiden yazılamaz; hesabı açınca bana göster, birlikte girelim.</p>
          <p className="mute">Gönderici adresi örneği: <code>bildirim@{d}</code> (Bildirim kuyruğu → Sağlayıcılar → "Gönderici e-posta adresi").</p>
        </Step>
      </>)}

      <section className="card">
        <h3 style={{ marginTop: 0 }}>Yayına çıkmadan önce son kontrol</h3>
        <p className="sub">Deneme sırasında eklenenleri temizle ve kapalı duran gerçek ayarları aç. Her kalem ilgili ekrana bağlıdır.</p>
        <ul className="checklist">
          <li><a href="/ilanlar">Örnek ilanlar</a>: başlığında "ÖRNEK" yazan açık artırma ve ilanları sil (<code>supabase/seed/ornek_veri_sil.sql</code>; veritabanında çalıştırmadan önce benimle konuş).</li>
          <li><a href="/valeler">Valeler</a> ve <a href="/bayiler">Bayiler</a>: <code>test.vale</code>, <code>test.bayi</code> ve "(TEST)" yazan firmaları askıya al / pasife al.</li>
          <li><a href="/ekspertiz-ayarlari">Ekspertiz ayarları</a>: "(TEST)" paketleri kapat, gerçek paket fiyatlarını gir, güvence IBAN ve hesap adını yaz.</li>
          <li><a href="/moduller">Modül anahtarları</a>: açılacak modülleri aç (ekspertiz, kurumsal üyelik, paketler, vale/bayi başvurusu).</li>
          <li><a href="/ayarlar">Ayarlar</a>: ücretler, bloke ve modül ücreti, artış tutarı, kontrol edilmiş değerlerde mi?</li>
          <li><a href="/sozlesmeler">Metinler ve sözleşmeler</a> ve <a href="/bilgi-sayfalari">Bilgi sayfaları</a>: kullanım koşulları, KVKK, ilan kuralları, çerez metni yazıldı ve yayınlandı mı? İçeriği olmayan bağlantı sitede görünmez.</li>
          <li><a href="/seo">SEO ayarları</a>: "Sitenin adresi" yazıldı mı, başlıklar ve paylaşım görseli girildi mi? En son <b>"Arama motorları siteyi indekslesin"</b> anahtarını aç, ardından Google Search Console'a sitemap.xml adresini ekle.</li>
          <li><a href="/cerez">Çerez ayarları</a>: Google Analytics ölçüm kimliğini gir (girince çerez şeridi kendiliğinden başlar) ve "Çerez politikası" metnini yayınla. Siteyi gizli pencerede açıp şeridi ve Kabul et / Reddet davranışını dene.</li>
          <li><a href="/sosyal">Sosyal medya hesapları</a>: adresler girildi mi?</li>
          <li><a href="/gorunum">Görünüm ve logo</a>: logo, favicon ve renkler son haliyle mi?</li>
          <li><a href="/personel">Personel</a>: herkesin rolü ve il yetkisi doğru mu? Geçici şifreler değişti mi?</li>
          <li><a href="/odeme-ayarlari">Ödeme ayarları</a>: gerçek sağlayıcı (iyzico, PayTR ya da banka sanal pos) seçildi, anahtarları girildi, komisyon ve taksit kuralları gözden geçirildi, "Para yükleme koşulları" sözleşmesi yayınlandı, sağlayıcı bağlantı kodu denendi mi? Mod ancak o zaman "Canlı" yapılır; o güne kadar para yükleme test kodu (123456) ile çalışır, yayına çıkmadan kapatılmalı.</li>
          <li>EİDS: canlı bağlantı kurulana kadar plaka doğrulaması test modundadır.</li>
        </ul>
      </section>
    </>
  );
}
