"use client";
import { useCallback, useEffect, useRef, useState, type ReactNode } from "react";
import { createBrowserSupabase } from "@/lib/supabase/client";
import { rpc } from "@/lib/listing/api";
import LegalBody from "@/components/LegalBody";

type Doc = { code: string; title: string; version: number; body: string | null; pdf_path: string | null; published_at: string };
export type LegalRef = { code: string; title: string };

// Sözleşmeyi pencerede gösterir. Kullanıcı sonuna kadar okuyunca "Okudum, kabul ediyorum" açılır.
export function LegalModal({ code, title, onClose, onAccept }: { code: string; title: string; onClose: () => void; onAccept?: () => void }) {
  const [sb] = useState(() => createBrowserSupabase());
  const [doc, setDoc] = useState<Doc | null | undefined>(undefined);
  const [atEnd, setAtEnd] = useState(false);
  const box = useRef<HTMLDivElement | null>(null);

  useEffect(() => {
    let live = true;
    rpc<Doc>(sb, "get_legal_document", { p_code: code }).then((r) => { if (live) setDoc(r.data ?? null); });
    return () => { live = false; };
  }, [sb, code]);

  useEffect(() => {
    const k = (e: KeyboardEvent) => { if (e.key === "Escape") onClose(); };
    document.addEventListener("keydown", k);
    const prev = document.body.style.overflow;
    document.body.style.overflow = "hidden";
    return () => { document.removeEventListener("keydown", k); document.body.style.overflow = prev; };
  }, [onClose]);

  const check = useCallback(() => {
    const el = box.current;
    if (el && el.scrollTop + el.clientHeight >= el.scrollHeight - 8) setAtEnd(true);
  }, []);
  useEffect(() => { if (doc !== undefined) check(); }, [doc, check]);

  const base = process.env.NEXT_PUBLIC_SUPABASE_URL;
  const dt = new Intl.DateTimeFormat("tr-TR", { dateStyle: "long", timeZone: "Europe/Istanbul" });
  const missing = doc === null;
  const canAccept = missing || atEnd;

  return (
    <div className="lg-back" onClick={onClose}>
      <div className="lg-box" role="dialog" aria-modal="true" aria-label={title} onClick={(e) => e.stopPropagation()}>
        <div className="lg-head">
          <div>
            <h2>{doc?.title ?? title}</h2>
            {doc && <small>Sürüm {doc.version} · Yayın tarihi {dt.format(new Date(doc.published_at))}</small>}
          </div>
          <button type="button" className="lg-x" onClick={onClose} aria-label="Kapat">×</button>
        </div>
        <div className="lg-scroll" ref={box} onScroll={check}>
          {doc === undefined && <p className="muted">Yükleniyor…</p>}
          {missing && <p className="muted">Bu metin henüz yayınlanmamış.</p>}
          {doc?.body && <LegalBody body={doc.body} onShown={check} />}
          {doc?.pdf_path && base && (
            <p>
              <a className="btn btn-n" href={`${base}/storage/v1/object/public/legal-docs/${doc.pdf_path}`} target="_blank" rel="noopener noreferrer">PDF olarak aç</a>
            </p>
          )}
        </div>
        <div className="lg-foot">
          {onAccept && !canAccept && doc !== undefined && <small className="muted">Kabul etmek için metni sonuna kadar kaydır.</small>}
          {onAccept ? <button type="button" className="btn btn-ghost" onClick={onClose}>Kapat</button>
            : <a className="lnk" href={`/yasal/${code}`} target="_blank" rel="noopener noreferrer">Ayrı sayfada aç</a>}
          {onAccept
            ? <button type="button" className="btn btn-p" disabled={!canAccept && doc !== undefined} onClick={onAccept}>Okudum, kabul ediyorum</button>
            : <button type="button" className="btn btn-p" onClick={onClose}>Kapat</button>}
        </div>
      </div>
    </div>
  );
}

// Kutucuk: işaretlemek için önce ilgili metin(ler) pencerede okunur.
// Metin bağlantıları da pencere açar. docs boşsa sıradan kutucuktur.
export function LegalCheckbox({ docs, checked, onChange, children }: {
  docs: LegalRef[]; checked: boolean; onChange: (v: boolean) => void;
  children: ReactNode | ((open: (code: string) => void) => ReactNode);
}) {
  const [read, setRead] = useState<Record<string, boolean>>({});
  const [open, setOpen] = useState<string | null>(null);

  const accept = (code: string) => {
    const next = { ...read, [code]: true };
    setRead(next);
    const left = docs.find((d) => !next[d.code]);
    if (left) setOpen(left.code);
    else { setOpen(null); onChange(true); }
  };
  const onBox = (v: boolean) => {
    if (!v) return onChange(false);
    const left = docs.find((d) => !read[d.code]);
    if (left) setOpen(left.code); else onChange(true);
  };
  const cur = docs.find((d) => d.code === open);

  return (
    <>
      <div className="chk">
        <input type="checkbox" checked={checked} onChange={(e) => onBox(e.target.checked)} />
        <span>{typeof children === "function" ? children(setOpen) : children}</span>
      </div>
      {cur && <LegalModal code={cur.code} title={cur.title} onClose={() => setOpen(null)} onAccept={() => accept(cur.code)} />}
    </>
  );
}

// Metin içinde tıklanınca pencere açan bağlantı (kutucuk dışında kullanım için)
export function LegalLink({ code, title, children }: { code: string; title: string; children: ReactNode }) {
  const [open, setOpen] = useState(false);
  return (
    <>
      <button type="button" className="lnk lg-link" onClick={() => setOpen(true)}>{children}</button>
      {open && <LegalModal code={code} title={title} onClose={() => setOpen(false)} onAccept={() => setOpen(false)} />}
    </>
  );
}

// Kutucuk yazısı içinde, tıklayınca ilgili metni pencerede açan bağlantı
export function DocLink({ code, open, children }: { code: string; open: (code: string) => void; children: ReactNode }) {
  return <button type="button" className="lnk lg-link" onClick={() => open(code)}>{children}</button>;
}
