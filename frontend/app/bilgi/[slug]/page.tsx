import type { Metadata } from "next";
import PageShell from "@/components/PageShell";
import InfoSections from "@/components/InfoSections";
import { getInfoPage } from "@/lib/api/public";

export const revalidate = 60;

type Props = { params: Promise<{ slug: string }> };
const SAFE = /^[a-z0-9][a-z0-9-]{1,59}$/;

async function load(slug: string) {
  return SAFE.test(slug) ? getInfoPage(slug) : null;
}

export async function generateMetadata({ params }: Props): Promise<Metadata> {
  const { slug } = await params;
  const p = await load(slug);
  return { title: `${p?.title ?? "Bilgilendirme"} | arabamabak.com` };
}

export default async function Page({ params }: Props) {
  const { slug } = await params;
  const p = await load(slug);
  return (
    <PageShell>
      <div className="stack">
        {!p ? (
          <section className="card card-wide">
            <h1>Sayfa bulunamadı</h1>
            <p style={{ margin: 0 }}>Bu sayfa henüz yayınlanmamış olabilir.</p>
          </section>
        ) : (
          <>
            <h1>{p.title}</h1>
            <section className="card card-wide"><InfoSections sections={p.sections} openFirst /></section>
          </>
        )}
      </div>
    </PageShell>
  );
}
