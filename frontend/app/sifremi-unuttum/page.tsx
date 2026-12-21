import type { Metadata } from "next";
import PageShell from "@/components/PageShell";
import ForgotForm from "./ForgotForm";

export const metadata: Metadata = { title: "Şifremi unuttum | arabamabak.com", robots: { index: false } };

export default function Page() {
  return (
    <PageShell>
      <ForgotForm />
    </PageShell>
  );
}
