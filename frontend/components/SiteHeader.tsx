import Link from "next/link";
import type { Theme } from "@/lib/api/types";
import HeaderAuth from "./HeaderAuth";
import SuspensionBanner from "./SuspensionBanner";

export default function SiteHeader({ theme }: { theme: Theme }) {
  const logo = theme.logo_url || "/logo.png";
  const icon = theme.footer_icon_url || "";
  return (
    <>
      <SuspensionBanner />
      <div className="adbar">
        <div className="wrap">
          <div className="adlabel">REKLAM</div>
          <div className="adslot" aria-label="Reklam alanı">Reklam alanı 970 × 90</div>
        </div>
      </div>
      <header className="hdr">
        <div className="wrap">
          <Link href="/" className="logo" aria-label="arabamabak.com ana sayfa">
            {/* eslint-disable-next-line @next/next/no-img-element */}
            <img src={logo} alt="arabamabak.com" />
          </Link>
          <nav aria-label="Ana menü" style={{ display: "contents" }}>
            <Link href="/ilanlar" className="plain">İlanlar</Link>
            <Link href="/kategoriler" className="plain">Kategoriler</Link>
          </nav>
          <form className="search" role="search" action="/ara">
            <label htmlFor="q" style={{ position: "absolute", left: -9999 }}>Araç ara</label>
            <input id="q" name="q" placeholder="Marka, model ya da ilan numarası ara" />
            <button type="submit" aria-label="Ara">
              <svg width="18" height="18" viewBox="0 0 18 18" aria-hidden="true" fill="none" stroke="#FFFFFF" strokeWidth="2">
                <circle cx="8" cy="8" r="5.5" /><path d="M12.5 12.5 L16 16" />
              </svg>
            </button>
          </form>
          {icon && (
            <Link href="/ekspertiz" className="hdr-ico-wrap" aria-hidden="true" tabIndex={-1}>
              {/* eslint-disable-next-line @next/next/no-img-element */}
              <img src={icon} alt="" className="hdr-ico" />
            </Link>
          )}
          <Link href="/ekspertiz" className="btn btn-h">Ekspertiz Yaptır</Link>
          <Link href="/ilan-ver" className="btn btn-n">İlan Ver</Link>
          <HeaderAuth />
        </div>
      </header>
    </>
  );
}
