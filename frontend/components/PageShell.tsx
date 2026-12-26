import type { ReactNode } from "react";
import { getTheme } from "@/lib/api/public";
import SiteHeader from "./SiteHeader";
import SiteFooter from "./SiteFooter";

// Üyelik ve hesap sayfalarının ortak çerçevesi (üst menü + dar içerik alanı + alt bilgi)
export default async function PageShell({ children, wide, full, topAd }: { children: ReactNode; wide?: boolean; full?: boolean; topAd?: boolean }) {
  const theme = await getTheme();
  return (
    <>
      <SiteHeader theme={theme} topAd={topAd} />
      <main className={full ? "pg pg-full" : wide ? "pg pg-wide" : "pg"}>{children}</main>
      <SiteFooter />
    </>
  );
}
