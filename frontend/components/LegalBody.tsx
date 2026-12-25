"use client";
import { useEffect, useState } from "react";
import { looksHtml, toSafeHtml } from "@/lib/richtext";

// Sözleşme gövdesi: eski düz yazı olduğu gibi, biçimli metin temizlenerek gösterilir.
export default function LegalBody({ body, onShown }: { body: string; onShown?: () => void }) {
  const html = looksHtml(body);
  const [safe, setSafe] = useState<string | null>(null);
  useEffect(() => { setSafe(html ? toSafeHtml(body) : null); }, [body, html]);
  useEffect(() => { onShown?.(); }, [safe, body, onShown]);
  if (!html) return <div className="lg-body" style={{ whiteSpace: "pre-wrap" }}>{body}</div>;
  if (safe === null) return <div className="lg-body" />;
  return <div className="lg-body" dangerouslySetInnerHTML={{ __html: safe }} />;
}
