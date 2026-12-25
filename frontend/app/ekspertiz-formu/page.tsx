import type { Metadata } from "next";
import PageShell from "@/components/PageShell";
import BlankForm from "./BlankForm";

export const metadata: Metadata = { title: "Araç Durum Formu (yazdırılabilir) | arabamabak.com", robots: { index: false } };

export default function Page() {
  return (
    <PageShell>
      <BlankForm />
    </PageShell>
  );
}
