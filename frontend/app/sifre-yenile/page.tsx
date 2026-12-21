import type { Metadata } from "next";
import PageShell from "@/components/PageShell";
import ResetForm from "./ResetForm";

export const metadata: Metadata = { title: "Yeni şifre | arabamabak.com", robots: { index: false } };

export default function Page() {
  return (
    <PageShell>
      <ResetForm />
    </PageShell>
  );
}
