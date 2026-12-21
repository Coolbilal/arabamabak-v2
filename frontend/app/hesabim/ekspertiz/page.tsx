import type { Metadata } from "next";
import Expertise from "./Expertise";

export const metadata: Metadata = { title: "Ekspertiz taleplerim | arabamabak.com", robots: { index: false } };

export default function Page() {
  return <Expertise />;
}
