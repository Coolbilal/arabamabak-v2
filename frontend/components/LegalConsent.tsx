"use client";
import Link from "next/link";
import { useEffect, useState } from "react";
import { rpc, type Sb } from "@/lib/listing/api";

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
        <label className="chk" key={p.code}>
          <input type="checkbox" checked={!!h.checked[p.code]} onChange={(e) => h.toggle(p.code, e.target.checked)} />
          <span>
            <Link href={`/yasal/${p.code}`} target="_blank" className="lnk">{p.title}</Link> metnini okudum, kabul ediyorum.
          </span>
        </label>
      ))}
    </div>
  );
}
