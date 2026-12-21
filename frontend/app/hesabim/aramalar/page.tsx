import type { Metadata } from "next";
import Searches from "./Searches";

export const metadata: Metadata = { title: "Favori aramalarım | arabamabak.com", robots: { index: false } };

export default function Page() {
  return <Searches />;
}
