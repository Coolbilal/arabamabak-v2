import type { Metadata } from "next";
import PageShell from "@/components/PageShell";
import ListingWizard from "./ListingWizard";

export const metadata: Metadata = { title: "İlan ver | arabamabak.com", robots: { index: false } };

export default function Page() {
  return (
    <PageShell wide>
      <ListingWizard />
    </PageShell>
  );
}
