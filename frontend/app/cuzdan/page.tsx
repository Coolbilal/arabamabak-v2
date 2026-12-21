import type { Metadata } from "next";
import PageShell from "@/components/PageShell";
import WalletClient from "./WalletClient";

export const metadata: Metadata = { title: "Cüzdanım | arabamabak.com", robots: { index: false } };

export default function Page() {
  return (
    <PageShell wide>
      <WalletClient />
    </PageShell>
  );
}
