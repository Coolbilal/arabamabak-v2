import Link from "next/link";
import { getSocialLinks, SOCIAL_ORDER } from "@/lib/api/public";
import { SOCIAL_META } from "./SocialIcons";

const cols: { title: string; links: [string, string][] }[] = [
  { title: "Bilgilendirme", links: [["Açık artırma nasıl işler", "/bilgi/acik-artirma"], ["Ücretler", "/bilgi/ucretler"], ["Sık sorulan sorular", "/bilgi/sss"]] },
  { title: "Hizmetler", links: [["Ekspertiz yaptır", "/ekspertiz"], ["İlan ver", "/ilan-ver"], ["Premium ilan", "/bilgi/premium"]] },
  { title: "Kurumsal", links: [["Hakkımızda", "/kurumsal/hakkimizda"], ["Bayi / vale başvurusu", "/is-ortagi"], ["İletişim", "/kurumsal/iletisim"]] },
  { title: "Yasal", links: [["Kullanım koşulları", "/yasal/kosullar"], ["Gizlilik ve KVKK", "/yasal/kvkk"], ["Çerez politikası", "/yasal/cerez"]] },
];

export default async function SiteFooter() {
  const social = await getSocialLinks();
  const have = SOCIAL_ORDER.filter((k) => social[k]);
  return (
    <footer className="ftr">
      <div className="wrap">
        <div className="cols">
          {cols.map((c) => (
            <div className="col" key={c.title}>
              <strong>{c.title}</strong>
              {c.links.map(([label, href]) => <Link key={href} href={href}>{label}</Link>)}
            </div>
          ))}
        </div>
        {have.length > 0 && (
          <div className="soc" aria-label="Sosyal medya hesaplarımız">
            <span>Bizi takip et:</span>
            {have.map((k) => (
              <a key={k} href={social[k]} target="_blank" rel="noopener noreferrer me" className="soc-i" style={{ background: SOCIAL_META[k].color }} aria-label={SOCIAL_META[k].label} title={SOCIAL_META[k].label}>{SOCIAL_META[k].glyph}</a>
            ))}
          </div>
        )}
        <div className="copy">© arabamabak.com · Şirket bilgileri buraya gelecek</div>
      </div>
    </footer>
  );
}
