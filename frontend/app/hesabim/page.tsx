import type { Metadata } from "next";
import PageShell from "@/components/PageShell";
import AccountClient from "./AccountClient";

export const metadata: Metadata = { title: "Hesabım | arabamabak.com", robots: { index: false } };

export default function Page() {
  return (
    <PageShell wide>
      <AccountClient />
    </PageShell>
  );
}
