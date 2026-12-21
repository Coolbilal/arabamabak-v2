"use client";
import Link from "next/link";
import { useCallback, useEffect, useState } from "react";
import { createBrowserSupabase } from "@/lib/supabase/client";
import { formatPrice, yearKm } from "@/lib/format";

type F = {
  id: string; public_code: string | null; listing_no: number; kind: string; status: string; title: string; price: number | null;
  city: string | null; brand: string | null; model: string | null; model_year: number | null; km: number | null; auction_starts_at: string | null;
};
const dt = new Intl.DateTimeFormat("tr-TR", { timeZone: "Europe/Istanbul", day: "2-digit", month: "2-digit", hour: "2-digit", minute: "2-digit" });

export default function Favorites() {
  const [rows, setRows] = useState<F[] | null>(null);
  const load = useCallback(async () => {
    const r = await createBrowserSupabase().rpc("my_favorites");
    setRows(Array.isArray(r.data) ? (r.data as F[]) : []);
  }, []);
  useEffect(() => { void load(); }, [load]);
  async function remove(id: string) {
    await createBrowserSupabase().rpc("remove_favorite", { p_listing: id });
    await load();
  }
  return (
    <div className="stack">
      <h1>Favori ilanlarım</h1>
      {rows === null ? <p>Yükleniyor…</p> : rows.length === 0 ? (
        <section className="card card-wide"><p style={{ marginTop: 0 }}>Henüz favori ilanın yok. İlan sayfasındaki “Favoriye ekle” düğmesini kullan.</p><Link href="/ilanlar" className="btn btn-p">İlanlara bak</Link></section>
      ) : (
        <div className="acc-list">
          {rows.map((x) => {
            const href = x.kind === "auction" ? `/acik-artirma/${x.id}` : `/ilan/${x.id}`;
            return (
              <article key={x.id} className="acc-row">
                <div className="acc-row-main">
                  <Link href={href} className="acc-row-t">{x.title || [x.brand, x.model].filter(Boolean).join(" ")}</Link>
                  <div className="acc-row-s">
                    {x.status !== "live" && <span className="acc-badge s-rejected">Yayında değil</span>}
                    <span>{x.kind === "auction" ? "Açık artırma" : "Ücretsiz ilan"}</span>
                    {x.public_code && <span>{x.public_code}</span>}
                    <span>{yearKm(x.model_year, x.km)}</span>
                    {x.city && <span>{x.city}</span>}
                    {x.auction_starts_at && <span>Başlangıç: {dt.format(new Date(x.auction_starts_at))}</span>}
                  </div>
                </div>
                <div className="acc-row-r">
                  <strong className="num">{x.price ? formatPrice(x.price) : "-"}</strong>
                  <div className="acc-row-b"><button type="button" className="btn btn-o" onClick={() => remove(x.id)}>Favoriden çıkar</button></div>
                </div>
              </article>
            );
          })}
        </div>
      )}
    </div>
  );
}
