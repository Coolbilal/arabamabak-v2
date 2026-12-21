import type { Metadata } from "next";
import PageShell from "@/components/PageShell";
import LoginForm from "./LoginForm";
import { safeNext } from "@/lib/auth/validate";

export const metadata: Metadata = { title: "Giriş yap | arabamabak.com", robots: { index: false } };

export default async function Page({ searchParams }: { searchParams: Promise<{ next?: string; hata?: string }> }) {
  const sp = await searchParams;
  return (
    <PageShell>
      <LoginForm next={safeNext(sp.next)} linkError={sp.hata === "baglanti"} />
    </PageShell>
  );
}
