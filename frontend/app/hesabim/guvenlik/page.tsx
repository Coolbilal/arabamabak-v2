import type { Metadata } from "next";
import Security from "./Security";

export const metadata: Metadata = { title: "Güvenlik | arabamabak.com", robots: { index: false } };

export default function Page() {
  return <Security />;
}
