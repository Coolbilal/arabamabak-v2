import type { Metadata } from "next";
import PageShell from "@/components/PageShell";
import SignupForm from "./SignupForm";

export const metadata: Metadata = { title: "Üye ol | arabamabak.com", robots: { index: false } };

export default function Page() {
  return (
    <PageShell>
      <SignupForm />
    </PageShell>
  );
}
