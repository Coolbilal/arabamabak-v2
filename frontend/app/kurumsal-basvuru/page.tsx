import type { Metadata } from "next";
import PageShell from "@/components/PageShell";
import CorporateForm from "./CorporateForm";

export const metadata: Metadata = { title: "Kurumsal üyelik başvurusu | arabamabak.com", robots: { index: false } };

export default function Page() {
  return (
    <PageShell wide>
      <CorporateForm />
    </PageShell>
  );
}
