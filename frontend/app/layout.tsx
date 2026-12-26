import type { ReactNode } from "react";
import type { Metadata, Viewport } from "next";
import { Inter } from "next/font/google";
import "./globals.css";
import { getTheme } from "@/lib/api/public";
import { themeVars } from "@/lib/theme";
import { getSeo, pageMeta, siteBase } from "@/lib/seo";
import { getCookieCfg } from "@/lib/cookies-server";
import CookieConsent from "@/components/CookieConsent";

const inter = Inter({ subsets: ["latin", "latin-ext"], display: "swap" });

// Sekme simgesi admin panelindeki "Görünüm ve logo" ekranından gelir; boşsa tarayıcı varsayılanı kullanılır.
export async function generateMetadata(): Promise<Metadata> {
  const [theme, seo] = await Promise.all([getTheme(), getSeo()]);
  const base = pageMeta(seo, seo.home.title, seo.home.description || seo.defaultDescription);
  return {
    ...base,
    metadataBase: new URL(siteBase(seo)),
    ...(seo.googleVerification || seo.bingVerification
      ? { verification: { ...(seo.googleVerification ? { google: seo.googleVerification } : {}), ...(seo.bingVerification ? { other: { "msvalidate.01": seo.bingVerification } } : {}) } }
      : {}),
    ...(theme.favicon_url ? { icons: { icon: theme.favicon_url, apple: theme.favicon_url } } : {}),
  };
}
export const viewport: Viewport = { width: "device-width", initialScale: 1 };

export default async function RootLayout({ children }: { children: ReactNode }) {
  const [theme, cookieCfg] = await Promise.all([getTheme(), getCookieCfg()]);
  return (
    <html lang="tr">
      <body className={inter.className} style={themeVars(theme)}>
        {children}
        {/* Çerez şeridi ve Analytics: yalnızca admin panelinde ölçüm kimliği girilip şerit açıksa çalışır */}
        <CookieConsent cfg={cookieCfg} />
      </body>
    </html>
  );
}
