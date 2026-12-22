import type { Metadata } from "next";
import PageShell from "@/components/PageShell";
import OfferClient from "./OfferClient";

export const metadata: Metadata = { title: "Açık artırmaya çıkar | arabamabak.com", robots: { index: false } };

export default async function Page({ params }: { params: Promise<{ id: string }> }) {
  const { id } = await params;
  return <PageShell><OfferClient id={id} /></PageShell>;
}
