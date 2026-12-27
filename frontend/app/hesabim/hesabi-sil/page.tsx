import type { Metadata } from "next";
import DeleteAccount from "./DeleteAccount";

export const metadata: Metadata = { title: "Hesabı sil | arabamabak.com", robots: { index: false } };

export default function Page() {
  return <DeleteAccount />;
}
