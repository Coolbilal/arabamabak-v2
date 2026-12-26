import type { Metadata } from "next";
import PageShell from "@/components/PageShell";
import ExpertiseForm from "./ExpertiseForm";
import { getSeo, pageMeta } from "@/lib/seo";

export async function generateMetadata(): Promise<Metadata> {
  const seo = await getSeo();
  return pageMeta(seo, seo.expertise.title, seo.expertise.description || "Aracını bulunduğu yerden alıp ekspertizini yaptırıyoruz. Talebini oluştur, süreci hesabından takip et.", "/ekspertiz");
}

export default function Page() {
  return (
    <PageShell wide>
      <ExpertiseForm />
    </PageShell>
  );
}
