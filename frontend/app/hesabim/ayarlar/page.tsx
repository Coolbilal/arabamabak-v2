import type { Metadata } from "next";
import Prefs from "./Prefs";

export const metadata: Metadata = { title: "Uygulama ayarları | arabamabak.com", robots: { index: false } };

export default function Page() {
  return <Prefs />;
}
