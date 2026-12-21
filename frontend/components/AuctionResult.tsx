"use client";
import { useCallback, useEffect, useState } from "react";
import { useRouter } from "next/navigation";
import { createBrowserSupabase } from "@/lib/supabase/client";
import { formatPrice } from "@/lib/format";
import Countdown from "./Countdown";

type Result = { role: "seller" | "buyer" | "none"; status: string; price: number; confirm_deadline: string | null; contact_visible: boolean };
type Contact = { full_name: string | null; phone: string | null; price: number };

// Açık artırma bittikten sonra: satıcıya onay/ret, kazanana durum ve (izin varsa) satıcı iletişimi.
// Tüm yetki denetimi sunucudadır; ziyaretçi için hiçbir şey gösterilmez.
export default function AuctionResult({ auctionId }: { auctionId: string }) {
  const router = useRouter();
  const [r, setR] = useState<Result | null>(null);
  const [contact, setContact] = useState<Contact | null>(null);
  const [busy, setBusy] = useState(false);
  const [err, setErr] = useState<string | null>(null);

  const load = useCallback(async () => {
    try {
      const sb = createBrowserSupabase();
      const res = await sb.rpc("my_auction_result", { p_auction: auctionId });
      if (res.error || !res.data) { setR(null); return; }
      const d = res.data as Result;
      setR(d);
      if (d.contact_visible) {
        const c = await sb.rpc("get_seller_contact", { p_auction: auctionId });
        if (!c.error && c.data) setContact(c.data as Contact);
      }
    } catch { setR(null); }
  }, [auctionId]);

  useEffect(() => { load(); }, [load]);
  // Onay beklerken durum birkaç saniyede bir yenilenir (süre dolunca sistem onaylar)
  useEffect(() => {
    if (r?.status !== "awaiting_owner") return;
    const id = setInterval(() => { load(); router.refresh(); }, 5000);
    return () => clearInterval(id);
  }, [r?.status, load, router]);

  async function decide(accept: boolean) {
    setBusy(true); setErr(null);
    try {
      const res = await createBrowserSupabase().rpc("owner_decide", { p_auction: auctionId, p_accept: accept });
      if (res.error) setErr(res.error.message || "İşlem yapılamadı");
      await load();
      router.refresh();
    } catch { setErr("Bağlantı hatası, tekrar dene"); }
    finally { setBusy(false); }
  }

  if (!r || r.role === "none" && !contact) return null;

  return (
    <div className="bp" aria-label="Açık artırma sonucu">
      {err && <p className="alert alert-err" role="alert" style={{ margin: 0 }}>{err}</p>}

      {r.role === "seller" && r.status === "awaiting_owner" && (
        <>
          <p style={{ margin: 0 }}><strong>Açık artırma bitti.</strong> Kazanan teklif: <strong>{formatPrice(r.price)}</strong>. Karar vermek için kalan süre:{" "}
            {r.confirm_deadline && <Countdown endsAt={r.confirm_deadline} />}</p>
          <p style={{ margin: 0, fontSize: 13 }}>Süre dolarsa sistem satışı otomatik onaylar.</p>
          <div className="bp-row">
            <button type="button" className="btn btn-l" disabled={busy} onClick={() => decide(true)}>Satışı onayla</button>
            <button type="button" className="btn btn-o" disabled={busy} onClick={() => decide(false)}>Reddet</button>
          </div>
        </>
      )}
      {r.role === "seller" && r.status === "sold" && <p style={{ margin: 0 }}>Satış onaylandı: <strong>{formatPrice(r.price)}</strong>.</p>}
      {r.role === "seller" && r.status === "owner_rejected" && <p style={{ margin: 0 }}>Kazanan teklifi reddettin.</p>}

      {r.role === "buyer" && r.status === "awaiting_owner" && (
        <p style={{ margin: 0 }}><strong>Kazanan teklif sende: {formatPrice(r.price)}.</strong> Satıcının onayı bekleniyor
          {r.confirm_deadline && <> (en geç <Countdown endsAt={r.confirm_deadline} />)</>}.</p>
      )}
      {r.role === "buyer" && r.status === "owner_rejected" && <p style={{ margin: 0 }}>Satıcı teklifi kabul etmedi. Blokeli tutarın iade edildi.</p>}
      {r.status === "sold" && r.role === "buyer" && <p style={{ margin: 0 }}><strong>Tebrikler, aracı kazandın: {formatPrice(r.price)}.</strong></p>}

      {contact && (
        <div className="bp-ask">
          <strong>Satıcı iletişim bilgisi</strong>
          <span>{contact.full_name ?? "-"}</span>
          <span>{contact.phone ? <a href={`tel:${contact.phone}`}>{contact.phone}</a> : "-"}</span>
        </div>
      )}
    </div>
  );
}
