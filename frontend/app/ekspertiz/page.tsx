import type { Metadata } from "next";
import PageShell from "@/components/PageShell";
import ExpertiseForm from "./ExpertiseForm";

export const metadata: Metadata = { title: "Ekspertiz yaptır | arabamabak.com", description: "Aracını bulunduğu yerden alıp ekspertizini yaptırıyoruz. Talebini oluştur, süreci hesabından takip et." };

export default function Page() {
  return (
    <PageShell wide>
      <ExpertiseForm />
    </PageShell>
  );
}
