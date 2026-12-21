import type { Metadata } from "next";
import Favorites from "./Favorites";

export const metadata: Metadata = { title: "Favori ilanlarım | arabamabak.com", robots: { index: false } };

export default function Page() {
  return <Favorites />;
}
