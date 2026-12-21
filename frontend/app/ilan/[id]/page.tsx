import type { Metadata } from "next";
import PageShell from "@/components/PageShell";
import ListingDetail, { fetchListing } from "@/components/ListingDetail";

type Props = { params: Promise<{ id: string }> };

export async function generateMetadata({ params }: Props): Promise<Metadata> {
  const { id } = await params;
  const l = await fetchListing(id);
  return { title: l ? `${l.title} | arabamabak.com` : "İlan | arabamabak.com", robots: l && l.status !== "live" ? { index: false } : undefined };
}

export default async function Page({ params }: Props) {
  const { id } = await params;
  return (
    <PageShell full>
      <ListingDetail id={id} />
    </PageShell>
  );
}
