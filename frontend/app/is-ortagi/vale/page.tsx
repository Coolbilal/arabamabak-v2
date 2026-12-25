import type { Metadata } from "next";
import PageShell from "@/components/PageShell";
import PartnerApplyForm from "../PartnerApplyForm";

export const metadata: Metadata = { title: "Vale başvurusu | arabamabak.com" };

export default function Page() {
  return (
    <PageShell wide>
      <PartnerApplyForm kind="valet" />
    </PageShell>
  );
}
