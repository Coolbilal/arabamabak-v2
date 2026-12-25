import type { Metadata } from "next";
import PageShell from "@/components/PageShell";
import GuaranteeClient from "./GuaranteeClient";

export const metadata: Metadata = { title: "Ekspertiz güvence bedeli | arabamabak.com", robots: { index: false, follow: false } };

export default async function Page({ params }: { params: Promise<{ token: string }> }) {
  const { token } = await params;
  return (
    <PageShell>
      <GuaranteeClient token={token} />
    </PageShell>
  );
}
