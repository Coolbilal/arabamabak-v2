import type { Metadata } from "next";
import Invoices from "./Invoices";

export const metadata: Metadata = { title: "Faturalarım | arabamabak.com", robots: { index: false } };

export default function Page() {
  return <Invoices />;
}
