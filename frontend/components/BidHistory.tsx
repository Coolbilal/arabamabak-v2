"use client";
import { useEffect, useState } from "react";
import { createBrowserSupabase } from "@/lib/supabase/client";
import { formatPrice } from "@/lib/format";

type Row = { id: number; amount: number; created_at: string; bidder: { first_name: string; from_city: string | null } | null };

// "Teklif sayısı" tıklanınca açılan pencere: araca verilen tüm teklifler (teklif veren, şehir, tutar, saat)
export default function BidHistory({ auctionId, count }: { auctionId: string; count: number }) {
  const [open, setOpen] = useState(false);
  const [rows, setRows] = useState<Row[] | null>(null);
  const [err, setErr] = useState("");

  useEffect(() => {
    if (!open) return;
    let alive = true;
    const load = async () => {
      const r = await createBrowserSupabase().rpc("list_auction_bids", { p_auction: auctionId, p_limit: 200, p_offset: 0 });
      if (!alive) return;
      if (r.error) { setErr(r.error.message); return; }
      setErr(""); setRows((r.data as Row[]) ?? []);
    };
    load();
    const t = setInterval(load, 2000);
    const onKey = (e: KeyboardEvent) => e.key === "Escape" && setOpen(false);
    window.addEventListener("keydown", onKey);
    return () => { alive = false; clearInterval(t); window.removeEventListener("keydown", onKey); };
  }, [open, auctionId]);

  const fmtTime = (s: string) => new Date(s).toLocaleString("tr-TR", { day: "2-digit", month: "2-digit", hour: "2-digit", minute: "2-digit", second: "2-digit", timeZone: "Europe/Istanbul" });

  return (
    <>
      <button type="button" className="bh-open num" onClick={() => setOpen(true)} title="Tüm teklifleri göster">{count}</button>
      {open && (
        <div className="bh-back" onClick={() => setOpen(false)}>
          <div className="bh-box" role="dialog" aria-modal="true" aria-label="Tüm teklifler" onClick={(e) => e.stopPropagation()}>
            <div className="bh-head">
              <h2>Tüm teklifler ({count})</h2>
              <button type="button" className="bh-x" onClick={() => setOpen(false)} aria-label="Kapat">×</button>
            </div>
            {err && <p className="alert alert-err" role="alert">{err}</p>}
            {rows === null && !err && <p className="muted">Yükleniyor…</p>}
            {rows && rows.length === 0 && <p className="muted">Henüz teklif yok.</p>}
            {rows && rows.length > 0 && (
              <ul className="bh-list">
                {rows.map((b, i) => (
                  <li key={b.id} className={i === 0 ? "top" : ""}>
                    <span className="bh-who">{b.bidder?.first_name ?? "Üye"}{b.bidder?.from_city ? `, ${b.bidder.from_city}` : ""}<small>{fmtTime(b.created_at)}</small></span>
                    <strong className="num">{formatPrice(b.amount)}</strong>
                  </li>
                ))}
              </ul>
            )}
          </div>
        </div>
      )}
    </>
  );
}
