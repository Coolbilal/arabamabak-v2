"use client";
import Link from "next/link";
import { useCallback, useEffect, useState } from "react";
import { createBrowserSupabase } from "@/lib/supabase/client";
import { formatPrice } from "@/lib/format";

type L = { id: string; listing_no: number; kind: string; status: string; title: string; price: number; created_at: string; published_at: string | null; expires_at: string | null; decision_note: string | null };
type Offer = { listing_id: string; title: string | null; votes: number; expires_at: string };
type Quota = { year_limit: number; year_used: number; year_remaining: number; max_live: number; live_now: number; can_submit_free: boolean };

const statusText: Record<string, string> = {
  draft: "Taslak", pending_approval: "Onay bekliyor", live: "Yayında", rejected: "Reddedildi",
  removed: "Kaldırıldı", passive: "Pasif", expired: "Süresi doldu", sold: "Satıldı",
};
const day = new Intl.DateTimeFormat("tr-TR", { timeZone: "Europe/Istanbul", day: "2-digit", month: "2-digit", year: "numeric" });

export default function MyListings() {
  const [rows, setRows] = useState<L[] | null>(null);
  const [quota, setQuota] = useState<Quota | null>(null);
  const [offers, setOffers] = useState<Offer[]>([]);
  const [msg, setMsg] = useState<{ kind: "ok" | "err"; text: string } | null>(null);
  const [busy, setBusy] = useState<string | null>(null);

  const load = useCallback(async () => {
    const sb = createBrowserSupabase();
    const [l, q, o] = await Promise.all([sb.rpc("my_listings"), sb.rpc("my_listing_quota"), sb.rpc("my_auction_offers")]);
    setOffers(Array.isArray(o.data) ? (o.data as Offer[]) : []);
    setRows(Array.isArray(l.data) ? (l.data as L[]) : []);
    const qr = Array.isArray(q.data) ? q.data[0] : null;
    if (qr) setQuota(qr as Quota);
  }, []);
  useEffect(() => { void load(); }, [load]);

  async function act(id: string, fn: "remove_my_listing" | "make_premium", ok: string) {
    if (fn === "remove_my_listing" && !window.confirm("Bu ilanı kaldırmak istediğine emin misin? Kaldırılan ilanın hakkı geri gelmez.")) return;
    setBusy(id); setMsg(null);
    const r = await createBrowserSupabase().rpc(fn, fn === "remove_my_listing" ? { p_id: id } : { p_listing: id });
    setBusy(null);
    if (r.error) return setMsg({ kind: "err", text: r.error.message });
    setMsg({ kind: "ok", text: ok });
    await load();
  }

  const link = (x: L) => (x.status === "draft" ? `/ilan-ver?id=${x.id}` : x.kind === "auction" ? `/acik-artirma/${x.id}` : `/ilan/${x.id}`);

  return (
    <div className="stack">
      <h1>İlanlarım</h1>
      {quota && (
        <p className="alert alert-info">Ücretsiz ilan hakkın: son 12 ayda <strong>{quota.year_used}/{quota.year_limit}</strong> kullandın, kalan <strong>{quota.year_remaining}</strong>. Aynı anda yayında en çok {quota.max_live} ücretsiz ilan olabilir.</p>
      )}
      {offers.map((o) => (
        <p key={o.listing_id} className="alert alert-info">
          <strong>{o.title || "İlanın"}</strong> açık artırmaya çıkmak için <strong>{o.votes}</strong> oy aldı. Son gün: {day.format(new Date(o.expires_at))}.{" "}
          <Link href={`/ilan/${o.listing_id}/acik-artirmaya-cik`}>Teklifi gör ve karar ver</Link>
        </p>
      ))}
      {msg && <p className={msg.kind === "ok" ? "alert alert-ok" : "alert alert-err"} role="status">{msg.text}</p>}
      {rows === null ? <p>Yükleniyor…</p> : rows.length === 0 ? (
        <section className="card card-wide"><p style={{ marginTop: 0 }}>Henüz ilanın yok.</p><Link href="/ilan-ver" className="btn btn-p">İlk ilanını ver</Link></section>
      ) : (
        <div className="acc-list">
          {rows.map((x) => (
            <article key={x.id} className="acc-row">
              <div className="acc-row-main">
                <Link href={link(x)} className="acc-row-t">{x.title || "Başlıksız taslak"}</Link>
                <div className="acc-row-s">
                  <span className={`acc-badge s-${x.status}`}>{statusText[x.status] ?? x.status}</span>
                  <span>{x.kind === "auction" ? "Açık artırma" : "Ücretsiz ilan"}</span>
                  <span>ILN no: {x.listing_no}</span>
                  <span>{x.published_at ? `Yayın: ${day.format(new Date(x.published_at))}` : `Oluşturma: ${day.format(new Date(x.created_at))}`}</span>
                  {x.expires_at && x.status === "live" && <span>Bitiş: {day.format(new Date(x.expires_at))}</span>}
                </div>
                {x.status === "rejected" && x.decision_note && <p className="acc-note">Red nedeni: {x.decision_note}</p>}
              </div>
              <div className="acc-row-r">
                <strong className="num">{x.price ? formatPrice(x.price) : "-"}</strong>
                <div className="acc-row-b">
                  <Link href={link(x)} className="btn btn-o">{x.status === "draft" ? "Devam et" : "Görüntüle"}</Link>
                  {x.status === "live" && x.kind === "free" && <button type="button" className="btn btn-n" disabled={busy === x.id} onClick={() => act(x.id, "make_premium", "İlanın premium yapıldı.")}>Premium yap</button>}
                  {["draft", "pending_approval", "live"].includes(x.status) && !(x.kind === "auction" && x.status !== "draft") && (
                    <button type="button" className="btn btn-o" disabled={busy === x.id} onClick={() => act(x.id, "remove_my_listing", "İlan kaldırıldı.")}>{x.status === "draft" ? "Sil" : "Kaldır"}</button>
                  )}
                </div>
              </div>
            </article>
          ))}
        </div>
      )}
    </div>
  );
}
