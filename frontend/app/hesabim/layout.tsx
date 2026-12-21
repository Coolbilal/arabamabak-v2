import type { ReactNode } from "react";
import PageShell from "@/components/PageShell";
import AccountNav from "./AccountNav";

// Hesabım çerçevesi: solda menü, sağda içerik
export default function HesabimLayout({ children }: { children: ReactNode }) {
  return (
    <PageShell full>
      <div className="acc">
        <AccountNav />
        <div className="acc-main">{children}</div>
      </div>
    </PageShell>
  );
}
