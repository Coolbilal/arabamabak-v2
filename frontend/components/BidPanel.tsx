"use client";
import Link from "next/link";
import { useCallback, useEffect, useState } from "react";
import { usePathname, useRouter } from "next/navigation";
import { createBrowserSupabase } from "@/lib/supabase/client";
import { formatPrice } from "@/lib/format";
import { useNow } from "./ticker";

type Seat = { seated: boolean; is_last_bidder?: boolean; can_leave?: boolean };

// "Masaya otur", teklif verme ve masadan ayrılma. Tüm denetim sunucudadır; burası yalnızca arayüzdür.
export default function BidPanel(props: {
  auctionId: string; status: string; nextMin: number; increment: number;
  blockAmount: number; moduleFee: number; startsAt: string; endsAt: string;
}) {
  const { auctionId, nextMin, increment, blockAmount, moduleFee, startsAt, endsAt } = props;
  const router = useRouter();
  const path = usePathname();
  const now = useNow();
  const [signedIn, setSignedIn] = useState<boolean | null>(null);
  const [seat, setSeat] = useState<Seat>({ seated: false });
  const [accept, setAccept] = useState(false);
  const [amount, setAmount] = useState<number>(nextMin);
  const [touched, setTouched] = useState(false);
  const [busy, setBusy] = useState(false);
  const [msg, setMsg] = useState<{ t: "ok" | "err"; s: string } | null>(null);

  const loadSeat = useCallback(async () => {
    const sb = createBrowserSupabase();
    const { data } = await sb.auth.getSession();
    setSignedIn(!!data.session);
    if (!data.session) return;
    const r = await sb.rpc("my_seat", { p_auction: auctionId });
    if (!r.error && r.data) setSeat(r.data as Seat);
  }, [auctionId]);

  useEffect(() => { loadSeat(); }, [loadSeat]);
  // Masadaysa durum (ör. teklifim geçildi) birkaç saniyede bir tazelenir
  useEffect(() => {
    if (!seat.seated) return;
    const id = setInterval(() => { if (document.visibilityState === "visible") loadSeat(); }, 3000);
    return () => clearInterval(id);
  }, [seat.seated, loadSeat]);
  // Teklif tutarı, kullanıcı elle değiştirmediyse en düşük geçerli teklife eşitlenir
  useEffect(() => { if (!touched) setAmount(nextMin); }, [nextMin, touched]);

  const started = now !== 0 && new Date(startsAt).getTime() <= now;
  const ended = now !== 0 && new Date(endsAt).getTime() <= now;
  const ok = (s: string) => setMsg({ t: "ok", s });
  const fail = (e: { message?: string } | null) => setMsg({ t: "err", s: e?.message || "İşlem yapılamadı" });

  async function run(fn: () => PromiseLike<{ error: { message?: string } | null }>, done: string) {
    setBusy(true); setMsg(null);
    const r = await fn();
    setBusy(false);
    if (r.error) { fail(r.error); await loadSeat(); return false; }
    ok(done);
    await loadSeat();
    router.refresh();
    return true;
  }

  const sit = () => run(() => createBrowserSupabase().rpc("sit_down", { p_auction: auctionId, p_accept_fee: accept }), "Masaya oturdun.");
  const leave = () => run(() => createBrowserSupabase().rpc("leave_seat", { p_auction: auctionId }), "Masadan ayrıldın, blokeli tutar çözülecek.");
  async function bid() {
    const ok2 = await run(() => createBrowserSupabase().rpc("place_bid", { p_auction: auctionId, p_amount: amount }), "Teklifin verildi.");
    if (ok2) setTouched(false);
  }

  if (ended) return null;
  const next = Math.max(nextMin, 0);

  return (
    <section className="ab bp" aria-label="Masa ve teklif">
      {msg && <p className={`alert ${msg.t === "ok" ? "alert-ok" : "alert-err"}`} role="status" style={{ margin: 0 }}>{msg.s}</p>}

      {signedIn === false && (
        <p style={{ margin: 0 }}>
          Masaya oturmak ve teklif vermek için <Link href={`/giris?next=${encodeURIComponent(path || "/")}`}>giriş yapmalısın</Link>.
        </p>
      )}

      {signedIn && !seat.seated && (
        <>
          <p style={{ margin: 0, fontSize: 14 }}>
            Masaya oturduğunda cüzdanından <strong>{formatPrice(blockAmount)}</strong> bloke edilir; masadan ayrılınca ya da açık artırma bitince çözülür.
            Modül ücreti: <strong>{formatPrice(moduleFee)}</strong>.
          </p>
          <label className="chk">
            <input type="checkbox" checked={accept} onChange={(e) => setAccept(e.target.checked)} />
            <span>Modül ücretini ve bloke tutarını kabul ediyorum.</span>
          </label>
          <div><button type="button" className="btn btn-l" disabled={busy || !accept} onClick={sit}>Masaya otur</button></div>
        </>
      )}

      {signedIn && seat.seated && (
        <>
          <p style={{ margin: 0, fontWeight: 600 }}>
            {seat.is_last_bidder ? "Son teklif sende." : "Masadasın."}
          </p>
          {started ? (
            <div className="bp-row">
              <label className="fld" style={{ margin: 0 }}>
                <span>Teklifin (₺)</span>
                <input
                  type="number" inputMode="numeric" min={next} step={increment || 1} value={amount}
                  onChange={(e) => { setTouched(true); setAmount(Number(e.target.value)); }}
                />
              </label>
              <button type="button" className="btn btn-p" disabled={busy || seat.is_last_bidder || amount < next} onClick={bid}>
                Teklif ver ({formatPrice(amount)})
              </button>
            </div>
          ) : (
            <p style={{ margin: 0, fontSize: 14 }}>Açık artırma başlayınca teklif verebilirsin.</p>
          )}
          {seat.can_leave && (
            <div><button type="button" className="btn btn-o" disabled={busy} onClick={leave}>Masadan ayrıl</button></div>
          )}
        </>
      )}
    </section>
  );
}
