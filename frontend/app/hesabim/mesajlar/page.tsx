import type { Metadata } from "next";
import Messages from "./Messages";

export const metadata: Metadata = { title: "Mesajlarım | arabamabak.com", robots: { index: false } };

export default function Page() {
  return <Messages />;
}
