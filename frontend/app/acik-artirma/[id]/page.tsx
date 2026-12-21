import type { Metadata } from "next";
import PageShell from "@/components/PageShell";
import ListingDetail, { listingMetadata } from "@/components/ListingDetail";

type Props = { params: Promise<{ id: string }> };

export async function generateMetadata({ params }: Props): Promise<Metadata> {
  const { id } = await params;
  return listingMetadata(id);
}

export default async function Page({ params }: Props) {
  const { id } = await params;
  return (
    <PageShell full>
      <ListingDetail id={id} />
    </PageShell>
  );
}
