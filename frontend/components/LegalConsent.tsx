"use client";
import { useEffect, useState } from "react";
import { rpc, type Sb } from "@/lib/listing/api";
import { DocLink, LegalCheckbox } from "@/components/LegalModal";

type Item = { code: string; title: string; version: number; has_pdf: boolean };

// Bir adımda kabul edilmesi gereken sözleşmeler. Sürümü olmayan (henüz yüklenmemiş) sözleşme istenmez.
// Veritabanı işlevi yoksa (0039 uygulanmadıysa) hiçbir şey istenmez, form bozulmaz.
export function useLegal(sb: Sb, place: string) {
  const [pending, setPending] = useState<Item[] | null>(null);
  const [checked, setChecked] = useState<Record<string, boolean>>({});

  useEffect(() => {
    let live = true;
    (async () => {
      const { data } = await rpc<Item[]>(sb, "my_legal_pending", { p_place: place });
      if (live) setPending(Array.isArray(data) ? data : []);
    })();
    return () => { live = false; };
  }, [sb, place]);

  const ready = pending !== null;
  const ok = ready && pending!.every((p) => checked[p.code]);
  const toggle = (code: string, v: boolean) => setChecked((o) => ({ ...o, [code]: v }));

  // Kabul kaydı sunucuya yazılır; hata iletisi ya da null döner
  async function accept(): Promise<string | null> {
    if (!pending || pending.length === 0) return null;
    const { error } = await rpc(sb, "accept_legal", { p_place: place, p_codes: pending.map((p) => p.code) });
    return error;
  }
  return { pending, ready, ok, checked, toggle, accept };
}

export function LegalChecks({ h }: { h: ReturnType<typeof useLegal> }) {
  if (!h.pending || h.pending.length === 0) return null;
  return (
    <div className="stack" style={{ gap: 6 }}>
      {h.pending.map((p) => (
        <LegalCheckbox key={p.code} docs={[{ code: p.code, title: p.title }]} checked={!!h.checked[p.code]} onChange={(v) => h.toggle(p.code, v)}>
          {(open) => <><DocLink code={p.code} open={open}>{p.title}</DocLink> metnini okudum, kabul ediyorum.</>}
        </LegalCheckbox>
      ))}
    </div>
  );
}
