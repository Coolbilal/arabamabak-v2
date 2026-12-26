"use client";
import type { ReactNode } from "react";
import { Badge } from "@/components/ui";

type Props = {
  cur: (k: string) => string;
  curBool: (k: string) => boolean;
  info: Record<string, { title?: string; description?: string }>;
  pages: { slug: string; title: string; active_sections: number }[];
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

/** SEO ayarlarını doldururken rehberlik eden açıklamalar + kendiliğinden kontrol listesi. */
export function SeoGuide({ cur, curBool, info, pages, go }: Props) {
  const url = cur("site_url");
  const contentPages = pages.filter((p) => p.active_sections > 0);
  const noDesc = contentPages.filter((p) => !(info[p.slug]?.description ?? "").trim());
  const longTitles = ["home", "listings", "categories", "expertise"].filter((k) => cur(`${k}_title`).length > 55);
  const checks: { ok: boolean; text: string; tab?: string; warn?: boolean }[] = [
    { ok: /^https:\/\/[^/]+$/.test(url), text: "Sitenin adresi yazılı (https://arabamabak.com)", tab: "general" },
    { ok: cur("site_name").trim() !== "", text: "Site adı yazılı", tab: "general" },
    { ok: cur("title_template").includes("%s"), text: "Başlık şablonu %s içeriyor", tab: "general" },
    { ok: cur("default_description").trim().length >= 70, text: "Varsayılan açıklama en az 70 karakter (öneri: 120-155)", tab: "general", warn: true },
    { ok: cur("og_image") !== "", text: "Paylaşım görseli yüklü (1200×630)", tab: "general", warn: true },
    { ok: cur("google_verification") !== "", text: "Google Search Console doğrulama kodu girili", tab: "general", warn: true },
    { ok: longTitles.length === 0, text: longTitles.length ? `Bazı sayfa başlıkları 55 karakterden uzun (Google kesebilir)` : "Sayfa başlıkları 55 karakteri aşmıyor", tab: "pages", warn: true },
    { ok: ["home", "listings", "categories", "expertise"].every((k) => cur(`${k}_description`).trim() !== ""), text: "4 ana sayfanın açıklaması yazılı (boşsa varsayılan kullanılır)", tab: "pages", warn: true },
    { ok: noDesc.length === 0, text: noDesc.length ? `${noDesc.length} içerikli bilgi sayfasının arama açıklaması boş` : "İçerikli bilgi sayfalarının açıklaması yazılı", tab: "info", warn: true },
  ];
  const must = checks.filter((c) => !c.warn);
  const mustOk = must.every((c) => c.ok);

  return (
    <section className="card">
      <h3 style={{ marginTop: 0 }}>Hazırlık kontrolü</h3>
      <p className="sub">Bu liste ayarlarına bakıp kendiliğinden işaretlenir. Kırmızı ✕ olanlar indekslemeyi açmadan önce mutlaka yapılmalı; sarı ! olanlar önerilir.</p>
      <ul className="seo-chk">
        {checks.map((c, i) => (
          <li key={i}>
            <span className={c.ok ? "ok" : c.warn ? "wr" : "er"}>{c.ok ? "✓" : c.warn ? "!" : "✕"}</span>
            <span>{c.text}</span>
            {!c.ok && c.tab && <button type="button" className="btn btn-o" onClick={() => go(c.tab!)}>Git</button>}
          </li>
        ))}
        <li>
          <span className={curBool("index_enabled") ? "ok" : "wr"}>{curBool("index_enabled") ? "✓" : "!"}</span>
          <span>İndeksleme {curBool("index_enabled") ? "AÇIK" : "kapalı"} {mustOk && !curBool("index_enabled") && <Badge tone="green">Zorunlular tamam, yayın günü açabilirsin</Badge>}</span>
        </li>
      </ul>

      <h3>Arama motorları neye bakar? (kısa özet)</h3>
      <Item title="1. Sayfa başlığı (title): en önemli etiket" open>
        <p>Google'ın sayfanın ne hakkında olduğunu anlamasında en güçlü sinyallerden biridir ve arama sonucunda mavi büyük yazı olarak görünür.</p>
        <ul>
          <li>Her sayfanın başlığı <b>farklı</b> olmalı. Aynı başlığı birden çok sayfada kullanma.</li>
          <li>Önemli kelimeyi <b>başa</b> yaz. Örnek: <code>Araç ilanları</code>, <code>Ekspertiz yaptır</code>.</li>
          <li>Yaklaşık <b>50-60 karakter</b> görünür; fazlası "…" ile kesilir (Google piksel genişliğine bakar, sayı kesin değildir). Bu yüzden panelde 55'in üstü uyarılır.</li>
          <li>Başlığa site adını yazma; <b>başlık şablonu</b> (<code>%s | arabamabak.com</code>) kendiliğinden ekler.</li>
          <li>Kelime doldurma ("ucuz araba satılık en iyi araba ilanları…") yapma; Google bunu cezalandırabilir.</li>
        </ul>
      </Item>
      <Item title="2. Açıklama (meta description)">
        <p>Doğrudan sıralamayı yükseltmez ama sonuçta başlığın altındaki gri yazıdır; ziyaretçinin <b>tıklayıp tıklamayacağını</b> etkiler.</p>
        <ul>
          <li>İdeal uzunluk <b>120-155 karakter</b>. Telefonda daha az görünür.</li>
          <li>Sayfanın ne sunduğunu ve ziyaretçiye faydasını yaz. Örnek: <i>"Açık artırmayla araç al ya da sat. Ekspertizli, onaylı ilanlar. Hemen üye ol."</i></li>
          <li>Her sayfa için farklı yaz. Boş bırakırsan varsayılan açıklama kullanılır (kötü değil ama özgün olan daha iyi).</li>
          <li>Google bazen yazdığın açıklamayı kullanmaz, aramaya uygun sayfa içeriğinden kendisi seçer; bu normaldir.</li>
        </ul>
      </Item>
      <Item title="3. Anahtar kelime etiketi (keywords)">
        <p>Google ve Bing bu etiketi <b>yok sayar</b>. Bu yüzden panelde böyle bir alan yoktur ve eklemene gerek yok.</p>
      </Item>
      <Item title="4. İndeksleme anahtarı, robots.txt ve sitemap.xml">
        <ul>
          <li><b>noindex</b>: "bu sayfayı Google'a ekleme" demektir. İndeksleme kapalıyken tüm sayfalar noindex'tir ve robots.txt her şeyi yasaklar.</li>
          <li><b>robots.txt</b>: arama robotlarına hangi bölümlere girmeyeceğini söyler. Açıkken hesap, cüzdan, giriş gibi özel sayfalar yasaklanır.</li>
          <li><b>sitemap.xml</b>: sitenin sayfa listesidir; Google'ın yeni ilanları daha çabuk bulmasını sağlar. İndeksleme açılınca kendiliğinden oluşur (anasayfa, ilanlar, bilgi sayfaları ve en yeni 2000 yayındaki ilan), saatte bir yenilenir.</li>
          <li><b>canonical</b>: aynı sayfaya birden çok adresle girilirse "asıl adres bu" demektir. Her sayfada kendiliğinden eklenir.</li>
          <li>Yayında olmayan (onay bekleyen, kaldırılan, süresi biten) ilanlar zaten noindex'tir.</li>
        </ul>
      </Item>
      <Item title="5. İlan sayfaları ve zengin sonuç (yapılandırılmış veri)">
        <p>Yayındaki her ilan sayfasına Google'ın anlayacağı biçimde "araç + fiyat" bilgisi (JSON-LD) eklenir. Bu, fiyatlı zengin sonuç çıkma <b>ihtimalini</b> artırır ama garanti etmez. Plaka hiçbir yerde yazılmaz.</p>
        <ul>
          <li>İlan başlığı şablonu (<code>{"{marka} {model} {yıl} - {il}"}</code>) iyi bir seçimdir: insanlar tam bu kelimeleri arar.</li>
          <li>İyi fotoğraf ve eksiksiz doldurulmuş ilan, hem Google'da hem tıklamada fark yaratır.</li>
        </ul>
      </Item>
      <Item title="6. Paylaşım görseli ve başlığı (Open Graph)">
        <p>WhatsApp, Facebook, X, Telegram'da bağlantı paylaşılınca çıkan kart içindir. <b>Google sıralamasını etkilemez</b>, ama paylaşımda tıklanmayı artırır.</p>
        <ul>
          <li>Görsel <b>1200×630</b> piksel, yazılar ortada olsun (kenarlar kırpılabilir). PNG/JPEG/WebP, en çok 2 MB.</li>
          <li>İlanlarda ilanın kendi <b>kapak fotoğrafı</b> kullanılır; yüklediğin görsel diğer sayfalar içindir.</li>
        </ul>
      </Item>
      <Item title="7. Hız, mobil uyum, HTTPS">
        <p>Bunlar panelden ayarlanmaz ama sıralamaya etkisi vardır: site <b>https</b> ile açılmalı (alan adı bağlanınca Vercel otomatik sağlar), telefonda düzgün görünmeli, sayfalar hızlı açılmalı. Sitenin mobil düzeni ve önbelleği buna göre yapıldı.</p>
      </Item>
      <Item title="8. İçerik: en önemli etken">
        <ul>
          <li>Bilgi sayfalarında (SSS, ücretler, açık artırma nasıl işler) <b>özgün, anlaşılır</b> metin yaz; başka siteden kopyalama.</li>
          <li>Sık sorulan soruları soru biçiminde başlık yap ("Açık artırmaya nasıl katılırım?"); insanlar tam böyle arar.</li>
          <li>İçeriği olmayan sayfalar siteye ve sitemap'e hiç girmez; boş sayfa Google'da kötü izlenim bırakır.</li>
        </ul>
      </Item>

      <h3>Alanlar nasıl doldurulur?</h3>
      <Item title="Sitenin adresi">
        <p>Alan adını bağladıktan sonra <code>https://arabamabak.com</code> yaz (sonunda <code>/</code> olmadan, <code>www</code> kullanacaksan onunla). Sitemap ve paylaşım bağlantıları buna göre oluşur. Yanlış yazarsan Google yanlış adresi görür; bağlamadan önce boş bırak.</p>
      </Item>
      <Item title="Başlık şablonu ve site adı">
        <p>Şablon <code>%s | arabamabak.com</code> ise "Araç ilanları" sayfası Google'da <i>Araç ilanları | arabamabak.com</i> görünür. Şablonun toplamı kısa olsun ki sayfa başlığına yer kalsın.</p>
      </Item>
      <Item title="Varsayılan açıklama">
        <p>Kendi açıklaması olmayan her sayfada kullanılır. Siteyi tek cümlede anlat: <i>"Araç açık artırması ve ilan sitesi: ekspertizli araçlara teklif ver, aracını güvenle sat."</i> (yaklaşık 100 karakter).</p>
      </Item>
      <Item title="Sayfa başlıkları sekmesi">
        <p>4 ana sayfa için başlık + açıklama. Altındaki <b>Google görünüm önizlemesi</b> sonucun nasıl çıkacağını gösterir. Örnekler:</p>
        <ul>
          <li>Anasayfa: <code>Araç açık artırma ve ikinci el araç ilanları</code></li>
          <li>İlanlar: <code>Satılık araç ilanları</code></li>
          <li>Ekspertiz: <code>Araç ekspertiz yaptır</code> (açıklama: nasıl çalıştığı, hangi illerde olduğu)</li>
        </ul>
      </Item>
      <Item title="Google Search Console doğrulama kodu (adım adım)">
        <ol>
          <li>search.google.com/search-console adresine Google hesabınla gir.</li>
          <li>"Mülk ekle" → <b>URL ön eki</b> seç → <code>https://arabamabak.com</code> yaz.</li>
          <li>Doğrulama yöntemi olarak <b>HTML etiketi</b>'ni seç. Çıkan etiketteki <code>content="..."</code> içindeki kodu (yalnızca kodu) buradaki kutuya yapıştır, Kaydet.</li>
          <li>Search Console'da "Doğrula"ya bas.</li>
          <li>Sol menüden <b>Site haritaları</b> → <code>sitemap.xml</code> yaz → Gönder (indeksleme açık olmalı).</li>
        </ol>
        <p>Bing için: bing.com/webmasters → siteyi ekle → doğrulama kodu kutusuna yapıştır. İstersen Bing, Google Search Console'dan siteyi doğrudan içe aktarabilir.</p>
      </Item>

      <h3>Yayın günü sırası</h3>
      <Item title="Sırayla yap" open>
        <ol>
          <li>Alan adını bağla (Yayına alma rehberi).</li>
          <li>Burada <b>Sitenin adresi</b>ni yaz.</li>
          <li>Başlıklar, açıklamalar ve paylaşım görselini doldur; yukarıdaki kontrol listesindeki kırmızıları gider.</li>
          <li>Örnek (ÖRNEK) ilanları ve TEST kayıtlarını temizle; yoksa Google'a girer.</li>
          <li>Doğrulama kodlarını yapıştır.</li>
          <li><b>İndekslemeyi aç</b>.</li>
          <li>Search Console'da doğrula ve sitemap.xml gönder.</li>
          <li>1-2 hafta sonra Search Console → <b>Sayfalar</b> raporundan kaç sayfanın dizine girdiğine bak.</li>
        </ol>
      </Item>
      <Item title="Sık yapılan hatalar">
        <ul>
          <li>İndekslemeyi test verileri duruyorken açmak.</li>
          <li>Her sayfaya aynı başlık/açıklama yazmak.</li>
          <li>Başlığı çok uzun yazmak ya da başlığa site adını elle eklemek (şablon zaten ekliyor).</li>
          <li>Sonucun hemen çıkmasını beklemek: Google yeni siteyi günler, bazen haftalar içinde tarar. Ayrıca belirli bir sıra <b>garanti edilemez</b>.</li>
          <li>Sitenin adresini sonda <code>/</code> ile ya da <code>http://</code> ile yazmak (sistem reddeder).</li>
        </ul>
      </Item>
    </section>
  );
}
