"use client";
import type { ReactNode } from "react";
import { Badge } from "@/components/ui";

type Props = {
  gaId: string;
  enabled: boolean;
  storeConsent: boolean;
  policyPublished: boolean | null; // null: bilinmiyor (yetki ya da işlev yok)
  statsRows: number; // çerez listesindeki istatistik satırı sayısı
  go: (tab: string) => void;
};

function Item({ title, children, open }: { title: string; children: ReactNode; open?: boolean }) {
  return (
    <details className="seo-g" open={open}>
      <summary>{title}</summary>
      <div className="seo-g-b">{children}</div>
    </details>
  );
}

/** Çerez ayarları rehberi: kendiliğinden kontrol listesi + açıklamalar. */
export function CookieGuide({ gaId, enabled, storeConsent, policyPublished, statsRows, go }: Props) {
  const checks: { ok: boolean; text: string; tab?: string; warn?: boolean; href?: string }[] = [
    { ok: /^G-[A-Z0-9]{4,20}$/.test(gaId), text: "Google Analytics ölçüm kimliği girili (G-XXXXXXXXXX)", tab: "general" },
    { ok: enabled, text: "Çerez şeridi açık", tab: "general" },
    { ok: policyPublished === true, text: policyPublished === null ? "Çerez politikası metni yayında mı? (bu bilgiye ulaşılamadı)" : "Çerez politikası metni yazılmış ve yayınlanmış (Metinler ve sözleşmeler > Çerez politikası)", href: "/sozlesmeler" },
    { ok: statsRows > 0, text: "Çerez listesinde istatistik çerezleri (_ga) yazılı", tab: "list", warn: true },
    { ok: storeConsent, text: "Ziyaretçi seçimleri ispat için kaydediliyor", tab: "general", warn: true },
  ];
  const must = checks.filter((c) => !c.warn);
  const mustOk = must.every((c) => c.ok);

  return (
    <section className="card">
      <h3 style={{ marginTop: 0 }}>Hazırlık kontrolü</h3>
      <p className="sub">Bu liste ayarlarına bakıp kendiliğinden işaretlenir. Kırmızı ✕ olanlar siteyi açmadan önce yapılmalı; sarı ! olanlar önerilir.</p>
      <ul className="seo-chk">
        {checks.map((c, i) => (
          <li key={i}>
            <span className={c.ok ? "ok" : c.warn ? "wr" : "er"}>{c.ok ? "✓" : c.warn ? "!" : "✕"}</span>
            <span>{c.text}</span>
            {!c.ok && c.tab && <button type="button" className="btn btn-o" onClick={() => go(c.tab!)}>Git</button>}
            {!c.ok && c.href && <a className="btn btn-o" href={c.href}>Git</a>}
          </li>
        ))}
      </ul>
      {mustOk && <p><Badge tone="green">Zorunlular tamam: şerit sitede görünür ve Analytics onayla çalışır</Badge></p>}

      <Item title="Bu ekran ne yapar?" open>
        <ul>
          <li>Sitenin altında bir çerez şeridi gösterir. Ziyaretçi <b>Reddet</b>, <b>Tercihler</b> ya da <b>Kabul et</b> der. Reddet ile Kabul et aynı büyüklükte ve aynı belirginlikte görünür.</li>
          <li><b>Şerit yalnızca iki şart birlikte sağlanınca görünür:</b> şerit açık olmalı ve Analytics ölçüm kimliği girilmiş olmalı. Kimlik boşken sitede hiçbir şey görünmez ve hiçbir takip kodu yüklenmez. Siteyi açtığında kimliği girersin, şerit kendiliğinden başlar.</li>
          <li>Ziyaretçi istatistik çerezlerini kabul etmeden Google Analytics <b>hiç yüklenmez</b>. Kabul ederse yüklenir, sonradan geri çekerse durur ve Analytics çerezleri silinir.</li>
          <li>Seçim, ziyaretçinin tarayıcısında 12 ay saklanır; sonra yeniden sorulur. Alt bilgideki "Çerez tercihleri" bağlantısıyla ziyaretçi seçimini istediği an değiştirebilir.</li>
        </ul>
      </Item>

      <Item title="İstatistik çerezi neden onay ister, zorunlu çerez neden istemez?">
        <ul>
          <li><b>Zorunlu çerezler</b> (giriş oturumu, çerez tercihinin kendisi): sitenin çalışması için gerekir, onay istenmez, kapatılamaz.</li>
          <li><b>İstatistik çerezleri</b> (Google Analytics): siteyi kullananlar hakkında ölçüm yapar. Bu yüzden ziyaretçiden önceden açık onay alınır. Onay verilmezse yüklenmez.</li>
          <li>Reklam ya da pazarlama çerezi (Google Ads, Facebook pikseli gibi) şu an YOK. Kullanmayı düşünürsen önce haber ver: yeni bir çerez grubu, yeni metinler ve yeniden onay gerekir.</li>
        </ul>
      </Item>

      <Item title="Google Analytics'i bağlama adımları">
        <ol>
          <li><b>analytics.google.com</b> adresinden Google hesabınla bir Analytics hesabı aç.</li>
          <li>Hesap içinde bir <b>Mülk</b> oluştur, sonra bir <b>Web veri akışı</b> ekle ve sitenin adresini yaz (örn. https://arabamabak.com).</li>
          <li>Veri akışı sayfasının sağ üstündeki <b>Ölçüm kimliğini</b> kopyala. <code>G-</code> ile başlar. Bu kimlik gizli değildir, sitede herkese açık görünür.</li>
          <li>Bu ekranda <b>Genel</b> sekmesine yapıştır ve kaydet. Şerit hemen yayına girer.</li>
          <li>Siteyi gizli pencerede aç, şeridi gör, <b>Kabul et</b> de. Analytics'te <b>Raporlar &gt; Gerçek zamanlı</b> sayfasında kendi ziyaretini görmelisin.</li>
          <li>Analytics'te <b>Yönetici &gt; Veri akışları &gt; (akış) &gt; Gelişmiş ölçüm</b> bölümünde istemediğin otomatik ölçümleri (ör. site içi arama) kapatabilirsin.</li>
          <li><b>Yönetici &gt; Veri ayarları &gt; Veri saklama</b> bölümünde olay verisi saklamayı 14 aya çıkarabilirsin (varsayılan 2 ay).</li>
          <li>Reklam özelliklerini (Google sinyalleri) açma; sitede bu özellikler zaten kapalı gönderilir.</li>
        </ol>
        <p>Not: Google, GA4'te IP adreslerini kaydetmediğini belirtir. Site ayrıca sayfa adreslerini sorgu kısmı olmadan gönderir.</p>
      </Item>

      <Item title="Takip kodunun HİÇ çalışmadığı sayfalar">
        <ul>
          <li>Hesabım (tüm bölümleri), cüzdan, giriş, üye ol, şifre sayfaları, kurumsal başvuru, ilan ver sihirbazı, güvence bağlantısı sayfası (gizli anahtar içerir), açık artırmaya çıkarma teklif sayfası.</li>
          <li>Yönetim paneli ve vale/bayi paneli ayrı sitelerdir; orada çerez şeridi ve Analytics hiç yoktur.</li>
        </ul>
      </Item>

      <Item title="Ne zaman «Herkese yeniden sor» denir?">
        <ul>
          <li>Çerez listesine yeni bir çerez türü eklediğinde ya da çerezlerin amacı değiştiğinde.</li>
          <li>Çerez politikasının anlamı önemli ölçüde değiştiğinde.</li>
          <li>Metinleri yalnızca düzeltirsen (yazım gibi) yeniden sormana gerek yoktur.</li>
          <li>Düğme, sürümü 1 artırır; tüm ziyaretçilere şerit yeniden gösterilir. Geri alınamaz.</li>
        </ul>
      </Item>

      <Item title="Onay kayıtları (ispat) nasıl tutulur?">
        <ul>
          <li>Ziyaretçi bir seçim yapınca veritabanına <b>rastgele bir kimlik, seçim (kabul/red), onay sürümü ve zaman</b> yazılır. Ad, IP adresi, tarayıcı bilgisi ya da üyelik bilgisi yazılmaz.</li>
          <li>Kayıtlar silinmez ve değiştirilemez. Bir uyuşmazlıkta "bu seçim şu tarihte yapıldı" diyebilmek içindir.</li>
          <li>Bir ziyaretçi aynı sürümde en çok 10 kez seçim değiştirebilir; sitenin tamamı için dakikalık bir üst sınır vardır.</li>
          <li>Kayıt en iyi çabayla yapılır: ziyaretçinin bağlantısı o anda kopuksa kayıt düşmeyebilir, ama seçimi yine de uygulanır.</li>
        </ul>
      </Item>

      <Item title="Avukatına sorulacaklar">
        <ul>
          <li>Reddet ve Kabul et düğmelerinin eşit görünmesi KVKK uygulamasına uygun mu (bu şekilde tasarlandı).</li>
          <li>Çerez politikası metni ve aydınlatma metni içeriği. (Metin: Metinler ve sözleşmeler &gt; Çerez politikası.)</li>
          <li>Google Analytics'in yurt dışına veri aktarımı için KVKK kapsamında gereken izin ve bilgilendirme.</li>
          <li>Zorunlu çerez sayılan "ab.sound" (teklif sesi tercihi) için sınıflandırma.</li>
          <li>Onay kayıtlarının saklama süresi.</li>
        </ul>
      </Item>

      <Item title="Sık hatalar">
        <ul>
          <li>Ölçüm kimliği yerine <code>UA-…</code> eski kimliği yazmak: yalnızca <code>G-…</code> kabul edilir.</li>
          <li>Şerit görünmüyor: Analytics kimliği boş ya da şerit kapalı olabilir. Genel sekmesindeki durum satırı nedenini yazar.</li>
          <li>Kendi ziyaretini Analytics'te göremiyorsan: reklam engelleyici açık olabilir ya da Reddet demiş olabilirsin. Gizli pencerede dene.</li>
          <li>Çerez politikası bağlantısı şeritte görünmüyorsa: politika metni henüz yayınlanmamıştır (bağlantı yalnızca yayınlanmış metinde gösterilir).</li>
        </ul>
      </Item>
    </section>
  );
}
