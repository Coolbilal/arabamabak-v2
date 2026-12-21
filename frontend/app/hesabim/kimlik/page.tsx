import type { Metadata } from "next";
import Identity from "./Identity";

export const metadata: Metadata = { title: "Kimlik doğrulama | arabamabak.com", robots: { index: false } };

export default function Page() {
  return <Identity />;
}
