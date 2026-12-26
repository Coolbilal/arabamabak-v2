import type { Metadata } from "next";
import PageShell from "@/components/PageShell";
import LegalBody from "@/components/LegalBody";
import { createAnonClient } from "@/lib/supabase/anon";
import { getSeo, pageMeta } from "@/lib/seo";

export const revalidate = 60;

type Props = { params: Promise<{ kod: string }> };
type Doc = { code: string; title: string; version: number; body: string | null; pdf_path: string | null; published_at: string };

// Eski bağlantılar (alt bilgi ve kayıt formu) Türkçe adlarla gelir
const ALIAS: Record<string, string> = { kosullar: "terms", kvkk: "kvkk" };
const SAFE = /^[a-z][a-z0-9_]{1,39}$/;

async function load(kod: string): Promise<Doc | null> {
  const code = ALIAS[kod] ?? kod;
  if (!SAFE.test(code)) return null;
  try {
    const { data, error } = await createAnonClient().rpc("get_legal_document", { p_code: code });
    if (error || !data) return null;
    return data as Doc;
  } catch {
    return null;
  }
}

export async function generateMetadata({ params }: Props): Promise<Metadata> {
  const { kod } = await params;
  const d = await load(kod);
  const seo = await getSeo();
  return pageMeta(seo, d?.title ?? "Yasal metin", undefined, `/yasal/${kod}`);
}

export default async function Page({ params }: Props) {
  const { kod } = await params;
  const d = await load(kod);
  const base = process.env.NEXT_PUBLIC_SUPABASE_URL;
  const dt = new Intl.DateTimeFormat("tr-TR", { dateStyle: "long", timeZone: "Europe/Istanbul" });
  return (
    <PageShell>
      <div className="stack">
        {!d ? (
          <section className="card card-wide">
            <h1>Metin bulunamadı</h1>
            <p style={{ margin: 0 }}>Bu metin henüz yayınlanmamış olabilir.</p>
          </section>
        ) : (
          <>
            <h1>{d.title}</h1>
            <p className="sub">Sürüm {d.version} · Yayın tarihi {dt.format(new Date(d.published_at))}</p>
            {d.body && (
              <section className="card card-wide">
                <LegalBody body={d.body} />
              </section>
            )}
            {d.pdf_path && base && (
              <p>
                <a className="btn btn-n" href={`${base}/storage/v1/object/public/legal-docs/${d.pdf_path}`} target="_blank" rel="noopener noreferrer">PDF olarak aç</a>
              </p>
            )}
          </>
        )}
      </div>
    </PageShell>
  );
}
