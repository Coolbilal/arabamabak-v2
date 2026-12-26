"use client";
import { useEffect, useState } from "react";
import { toSafeHtml } from "@/lib/richtext";

type Sec = { id: number; title: string; body: string };

// Bilgi sayfası alt başlıkları: tıklayınca açılır kapanır. Metinler temizlenerek gösterilir.
export default function InfoSections({ sections, openFirst = false }: { sections: Sec[]; openFirst?: boolean }) {
  const [html, setHtml] = useState<Record<number, string>>({});
  const [allOpen, setAllOpen] = useState(false);
  useEffect(() => {
    setHtml(Object.fromEntries(sections.map((s) => [s.id, toSafeHtml(s.body)])));
  }, [sections]);
  return (
    <div className="info-acc">
      {sections.length > 2 && (
        <button type="button" className="lnk lg-link info-all" onClick={() => setAllOpen((v) => !v)}>
          {allOpen ? "Tümünü kapat" : "Tümünü aç"}
        </button>
      )}
      {sections.map((s, i) => (
        <details key={`${s.id}-${allOpen}`} open={allOpen || (openFirst && i === 0)}>
          <summary>{s.title}</summary>
          <div className="lg-body" dangerouslySetInnerHTML={{ __html: html[s.id] ?? "" }} />
        </details>
      ))}
    </div>
  );
}
