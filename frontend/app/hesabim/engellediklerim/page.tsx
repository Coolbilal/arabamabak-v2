import type { Metadata } from "next";
import Blocks from "./Blocks";

export const metadata: Metadata = { title: "Engellediklerim | arabamabak.com", robots: { index: false } };

export default function Page() {
  return <Blocks />;
}
