import type { Metadata } from "next";
import AccountClient from "./AccountClient";

export const metadata: Metadata = { title: "Hesap bilgilerim | arabamabak.com", robots: { index: false } };

export default function Page() {
  return <AccountClient />;
}
