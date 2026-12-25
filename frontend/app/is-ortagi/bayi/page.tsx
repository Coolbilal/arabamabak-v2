import type { Metadata } from "next";
import PageShell from "@/components/PageShell";
import PartnerApplyForm from "../PartnerApplyForm";

export const metadata: Metadata = { title: "Bayi başvurusu | arabamabak.com" };

export default function Page() {
  return (
    <PageShell wide>
      <PartnerApplyForm kind="dealer" />
    </PageShell>
  );
}
