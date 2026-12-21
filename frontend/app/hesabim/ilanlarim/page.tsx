import type { Metadata } from "next";
import MyListings from "./MyListings";

export const metadata: Metadata = { title: "İlanlarım | arabamabak.com", robots: { index: false } };

export default function Page() {
  return <MyListings />;
}
