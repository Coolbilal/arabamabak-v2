import Link from "next/link";

const cols: { title: string; links: [string, string][] }[] = [
  { title: "Bilgilendirme", links: [["Açık artırma nasıl işler", "/bilgi/acik-artirma"], ["Ücretler", "/bilgi/ucretler"], ["Sık sorulan sorular", "/bilgi/sss"]] },
  { title: "Hizmetler", links: [["Ekspertiz yaptır", "/ekspertiz"], ["İlan ver", "/ilan-ver"], ["Premium ilan", "/bilgi/premium"]] },
  { title: "Kurumsal", links: [["Hakkımızda", "/kurumsal/hakkimizda"], ["Bayi / vale başvurusu", "/is-ortagi"], ["İletişim", "/kurumsal/iletisim"]] },
  { title: "Yasal", links: [["Kullanım koşulları", "/yasal/kosullar"], ["Gizlilik ve KVKK", "/yasal/kvkk"], ["Çerez politikası", "/yasal/cerez"]] },
];

export default function SiteFooter() {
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
        <div className="copy">© arabamabak.com · Şirket bilgileri buraya gelecek</div>
      </div>
    </footer>
  );
}
