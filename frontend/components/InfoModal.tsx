"use client";
import { useEffect, useState } from "react";
import { createBrowserSupabase } from "@/lib/supabase/client";
import { rpc } from "@/lib/listing/api";
import InfoSections from "@/components/InfoSections";
import { LegalModal } from "@/components/LegalModal";

type Page = { slug: string; title: string; sections: { id: number; title: string; body: string }[] };

// Bilgi sayfasını pencerede açar. Alt başlıklar tıklayınca açılır.
export function InfoModal({ slug, title, onClose }: { slug: string; title: string; onClose: () => void }) {
  const [sb] = useState(() => createBrowserSupabase());
  const [page, setPage] = useState<Page | null | undefined>(undefined);

  useEffect(() => {
    let live = true;
    rpc<Page>(sb, "get_info_page", { p_slug: slug }).then((r) => { if (live) setPage(r.data ?? null); });
    return () => { live = false; };
  }, [sb, slug]);

  useEffect(() => {
    const k = (e: KeyboardEvent) => { if (e.key === "Escape") onClose(); };
    document.addEventListener("keydown", k);
    const prev = document.body.style.overflow;
    document.body.style.overflow = "hidden";
    return () => { document.removeEventListener("keydown", k); document.body.style.overflow = prev; };
  }, [onClose]);

  return (
    <div className="lg-back" onClick={onClose}>
      <div className="lg-box" role="dialog" aria-modal="true" aria-label={title} onClick={(e) => e.stopPropagation()}>
        <div className="lg-head">
          <h2>{page?.title ?? title}</h2>
          <button type="button" className="lg-x" onClick={onClose} aria-label="Kapat">×</button>
        </div>
        <div className="lg-scroll">
          {page === undefined && <p className="muted">Yükleniyor…</p>}
          {page === null && <p className="muted">Bu sayfa şu an yayında değil.</p>}
          {page && <InfoSections sections={page.sections} openFirst />}
        </div>
        <div className="lg-foot">
          <a className="lnk" href={`/bilgi/${slug}`} target="_blank" rel="noopener noreferrer">Ayrı sayfada aç</a>
          <button type="button" className="btn btn-p" onClick={onClose}>Kapat</button>
        </div>
      </div>
    </div>
  );
}

// Alt bilgi bağlantısı: bilgi sayfası ve sözleşme pencerede açılır; sağ tık ve yeni sekme için gerçek adres de vardır.
export default function FooterLink({ kind, refKey, href, label }: { kind: "page" | "legal"; refKey: string; href: string; label: string }) {
  const [open, setOpen] = useState(false);
  return (
    <>
      <a href={href} onClick={(e) => { if (e.metaKey || e.ctrlKey || e.shiftKey || e.button !== 0) return; e.preventDefault(); setOpen(true); }}>{label}</a>
      {open && kind === "page" && <InfoModal slug={refKey} title={label} onClose={() => setOpen(false)} />}
      {open && kind === "legal" && <LegalModal code={refKey} title={label} onClose={() => setOpen(false)} />}
    </>
  );
}
