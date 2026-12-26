import Link from "next/link";
import { getFooter, getSocialLinks, getTheme, SOCIAL_ORDER } from "@/lib/api/public";
import FooterLink from "@/components/InfoModal";
import { SOCIAL_META } from "./SocialIcons";

const cols: { title: string; links: [string, string][] }[] = [
  { title: "Bilgilendirme", links: [["Açık artırma nasıl işler", "/bilgi/acik-artirma"], ["Ücretler", "/bilgi/ucretler"], ["Sık sorulan sorular", "/bilgi/sss"]] },
  { title: "Hizmetler", links: [["Ekspertiz yaptır", "/ekspertiz"], ["İlan ver", "/ilan-ver"], ["Premium ilan", "/bilgi/premium"]] },
  { title: "Kurumsal", links: [["Hakkımızda", "/kurumsal/hakkimizda"], ["Bayi / vale başvurusu", "/is-ortagi"], ["İletişim", "/kurumsal/iletisim"]] },
  { title: "Yasal", links: [["Kullanım koşulları", "/yasal/kosullar"], ["Gizlilik ve KVKK", "/yasal/kvkk"], ["Çerez politikası", "/yasal/cerez"]] },
];

export default async function SiteFooter() {
  const [social, dyn, theme] = await Promise.all([getSocialLinks(), getFooter(), getTheme()]);
  const icon = theme.favicon_url || "";
  // 0040 uygulanmadıysa eski sabit düzen; uygulandıysa yönetilebilir menü
  const groups = dyn
    ? dyn.map((g) => ({ code: g.code, title: g.title, links: g.links }))
    : cols.map((c) => ({ code: c.title, title: c.title, links: c.links.map(([label, href]) => ({ label, href, kind: "path" as const, ref: href })) }));
  const have = SOCIAL_ORDER.filter((k) => social[k]);
  return (
    <footer className="ftr">
      <div className="wrap">
        <div className="cols">
          {groups.map((c) => (
            <div className="col" key={c.code}>
              <strong>{c.title}</strong>
              {c.links.map((l) => l.kind === "path"
                ? (/^https:/.test(l.href)
                    ? <a key={l.href + l.label} href={l.href} target="_blank" rel="noopener noreferrer">{l.label}</a>
                    : <Link key={l.href + l.label} href={l.href}>
                        {icon && l.href === "/ekspertiz" && /* eslint-disable-next-line @next/next/no-img-element */ <img src={icon} alt="" width={18} height={18} className="ftr-ico" />}
                        {l.label}
                      </Link>)
                : <FooterLink key={l.href} kind={l.kind} refKey={l.ref} href={l.href} label={l.label} />)}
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
