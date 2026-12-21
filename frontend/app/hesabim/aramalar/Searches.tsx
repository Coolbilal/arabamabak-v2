"use client";
import Link from "next/link";
import { useCallback, useEffect, useState } from "react";
import { createBrowserSupabase } from "@/lib/supabase/client";

type S = { id: string; name: string; filters: Record<string, string>; created_at: string };
const label: Record<string, string> = { tur: "Tür", sinif: "Sınıf", il: "İl no", marka: "Marka no", model: "Model no", yil_min: "Yıl ≥", yil_max: "Yıl ≤", km_max: "Km ≤", fiyat_min: "Fiyat ≥", fiyat_max: "Fiyat ≤", sirala: "Sıralama" };

export default function Searches() {
  const [rows, setRows] = useState<S[] | null>(null);
  const load = useCallback(async () => {
    const r = await createBrowserSupabase().rpc("my_saved_searches");
    setRows(Array.isArray(r.data) ? (r.data as S[]) : []);
  }, []);
  useEffect(() => { void load(); }, [load]);
  async function remove(id: string) {
    if (!window.confirm("Bu aramayı silmek istiyor musun?")) return;
    await createBrowserSupabase().rpc("delete_saved_search", { p_id: id });
    await load();
  }
  return (
    <div className="stack">
      <h1>Favori aramalarım</h1>
      {rows === null ? <p>Yükleniyor…</p> : rows.length === 0 ? (
        <section className="card card-wide"><p style={{ marginTop: 0 }}>Kayıtlı aramaın yok. İlanlar sayfasında süzgeç seçip “Bu aramayı kaydet” de.</p><Link href="/ilanlar" className="btn btn-p">İlanlara bak</Link></section>
      ) : (
        <div className="acc-list">
          {rows.map((s) => (
            <article key={s.id} className="acc-row">
              <div className="acc-row-main">
                <Link href={`/ilanlar?${new URLSearchParams(s.filters).toString()}`} className="acc-row-t">{s.name}</Link>
                <div className="acc-row-s">{Object.entries(s.filters).map(([k, v]) => <span key={k}>{label[k] ?? k}: {v}</span>)}</div>
              </div>
              <div className="acc-row-r"><div className="acc-row-b">
                <Link href={`/ilanlar?${new URLSearchParams(s.filters).toString()}`} className="btn btn-n">Aramayı aç</Link>
                <button type="button" className="btn btn-o" onClick={() => remove(s.id)}>Sil</button>
              </div></div>
            </article>
          ))}
        </div>
      )}
    </div>
  );
}
