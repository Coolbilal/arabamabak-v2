import type { Metadata } from "next";
import Overview from "./Overview";

export const metadata: Metadata = { title: "Hesabım | arabamabak.com", robots: { index: false } };

export default function Page() {
  return <Overview />;
}
